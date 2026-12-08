# AgentStack runs one Nexus; the previous place survives only as a client
# address and as the shared Herdr/Curriculum until its old threads refresh.
{
  config,
  inputs,
  lib,
  pkgs,
  user,
  ...
}:
let
  data = builtins.fromJSON (builtins.readFile ./flow-agent-stack.json);
  inherit (data) place legacyPlace;
  system = pkgs.stdenv.hostPlatform.system;
  home = config.home.homeDirectory;
  packages = inputs.${data.source}.packages.${system};
  runtime = packages.default;
  configure = packages.nexus-configure;
  roots = config.criomosHome.isolatedRoots.${place};
  herdr = config.criomosHome.herdrSessions.${legacyPlace};
  legacyCurriculum = config.criomosHome.curriculumInstances.${legacyPlace};
  unit = "flow-nexus-${lib.removePrefix "v" place}";
  legacyUnit = "flow-nexus-${lib.removePrefix "v" legacyPlace}";
  unitPath = "${config.xdg.configHome}/systemd/user/${unit}.service";
  state = "${config.xdg.stateHome}/nexus/${place}";
  xdg = "${config.xdg.configHome}/nexus-${place}";
  clientConfig = "${xdg}/nexus";
  compiledConfig = "${clientConfig}/${place}";
  matrix = "${state}/${data.matrixFile}";
  backupDirectory = "${state}/${data.storeBackup.directory}";
  backupDeclaration = lib.removePrefix "${config.xdg.configHome}/" (
    "${compiledConfig}/${data.storeBackup.declaration}"
  );
  handMadeBase = "${state}-payload/${unit}.service";
  forwarded = "nexus/${legacyPlace}/${data.ordinarySocket}";
  ordinary = "${roots.runtimeHome}/${data.ordinarySocket}";
  q = lib.escapeShellArg;
  curriculumLaunchHome = "${config.xdg.stateHome}/${data.curriculum.stateSubdirectory}";
  curriculumLaunchFile = "${curriculumLaunchHome}/${data.curriculum.launchEnvironment}";
  curriculumAssignment = "CURRICULUM_RECORDS_DIR=${q "${home}/${data.curriculum.recordsDirectory}"}";
  isolatedCommand = import ../../../../lib/isolated-command.nix { inherit lib pkgs; };
  core = "${pkgs.coreutils}/bin";
  prerequisites = [
    "${herdr.unit}.service"
    "${legacyCurriculum.unit}.service"
  ];
  # Read only. In particular, never start A to check it or move its state.
  legacyPreflight = ''
    runtimeRoot="/run/user/$(id -u)"
    legacyState=$(XDG_RUNTIME_DIR="$runtimeRoot" ${pkgs.systemd}/bin/systemctl --user show ${q "${legacyUnit}.service"} --property=ActiveState --value)
    if [[ $legacyState != inactive && $legacyState != failed ]]; then
      errorEcho "AgentStack: the previous Flow unit is not stopped; refusing the Home cut."
      exit 1
    fi
    forward="$runtimeRoot"/${q forwarded}
    target="$runtimeRoot"/${q ordinary}
    if [[ -e $forward || -L $forward ]]; then
      if [[ ! -L $forward || $(readlink -- "$forward") != "$target" ]]; then
        errorEcho "AgentStack: the old ordinary socket is not the expected link to the new place."
        exit 1
      fi
    fi
    # Home Manager's force is limited to replacing this known bootstrap link.
    fragment=${q unitPath}
    if [[ -e $fragment || -L $fragment ]]; then
      if [[ ! -L $fragment ]]; then
        errorEcho "AgentStack: unmanaged Flow fragment is not a symlink."
        exit 1
      fi
      case $(readlink -- "$fragment") in
        ${q handMadeBase}|/nix/store/*-home-manager-files/*) ;;
        *) errorEcho "AgentStack: the Flow fragment is neither the bootstrap nor Home-managed."; exit 1 ;;
      esac
    fi
    # Adopt only the existing one-field launch input for Next's external
    # Curriculum. Refuse an unknown source or any other environment keys.
    curriculumHome=${q curriculumLaunchHome}
    curriculumFile=${q curriculumLaunchFile}
    if [[ -L $curriculumHome || ( -e $curriculumHome && ( ! -d $curriculumHome || ! -O $curriculumHome ) ) ]]; then
      errorEcho "AgentStack: refusing an unowned Curriculum launch directory."
      exit 1
    fi
    if [[ -L $curriculumFile ]]; then
      case $(readlink -- "$curriculumFile") in
        /nix/store/*-home-manager-files/*) ;;
        *) errorEcho "AgentStack: unknown Curriculum launch link."; exit 1 ;;
      esac
    elif [[ -e $curriculumFile ]]; then
      if [[ ! -f $curriculumFile || ! -O $curriculumFile ]] ||
        [[ $(${pkgs.gnugrep}/bin/grep -Ev '^[[:space:]]*(#|$)' -- "$curriculumFile") != ${q curriculumAssignment} ]]; then
        errorEcho "AgentStack: Curriculum launch file is not the expected records-only input."
        exit 1
      fi
    fi
    unset runtimeRoot legacyState forward target fragment curriculumHome curriculumFile
  '';
in
{
  config = lib.mkIf (builtins.elem data.capability user.capabilities) {
    criomosHome.isolatedRoots.${place} = {
      home = "${state}/${data.executionHome}";
      configHome = xdg;
      stateHome = state;
      runtimeHome = "nexus/${place}";
      variables.CLAUDE_CONFIG_DIR = "${home}/.claude";
      path = [
        "${herdr.package}/bin"
        "${config.criomos.corePackages.flowId}/bin"
      ];
    };

    criomosHome.ownedDirectories.absolute = [
      clientConfig
      compiledConfig
      backupDirectory
    ];

    # Home declares where the Nexus may back up its Matrix. Only the Nexus
    # copies and verifies the store, before opening it for an upgrade.
    xdg.configFile.${backupDeclaration}.text = "«${backupDirectory}»\n";
    xdg.configFile."user-tmpfiles.d/${data.storeBackup.tmpfiles}".text =
      "d ${backupDirectory} ${data.storeBackup.mode} - - -\n";

    systemd.user.services.${unit} = {
      Unit = {
        Description = "Flow Nexus at ${place}";
        Wants = prerequisites;
        After = prerequisites ++ [ "systemd-tmpfiles-setup.service" ];
      };
      Service = {
        Type = "notify";
        NotifyAccess = "main";
        UMask = "0077";
        ConfigurationDirectory = "nexus-${place}";
        ConfigurationDirectoryMode = "0700";
        StateDirectory = "nexus/${place}";
        StateDirectoryMode = "0700";
        RuntimeDirectory = roots.runtimeHome;
        RuntimeDirectoryMode = "0700";
        RuntimeDirectoryPreserve = "no";
        WorkingDirectory = state;
        MemoryMax = data.memoryMax;
        MemorySwapMax = data.memorySwapMax;
        Restart = "no";
        # The steady-state service cannot silently start on an empty Matrix.
        ExecStartPre = [
          "${core}/test -f ${matrix}"
          "${core}/test ! -L ${matrix}"
        ];
        ExecStart = isolatedCommand {
          variables = roots.environment;
          passed = [ "NOTIFY_SOCKET" ];
          argv = [
            "${runtime}/bin/flow-nexus-daemon"
            place
          ];
        };
      };
      Install.WantedBy = [ "default.target" ];
    };

    # Next still owns the live Curriculum launch and socket. Home declares
    # only the input it sources on startup; do not replace the transient unit.
    home.file.flowAgentStackCurriculumRecords = {
      target = lib.removePrefix "${home}/" curriculumLaunchFile;
      text = curriculumAssignment + "\n";
      force = true; # Its preflight above proves exactly what may be adopted.
    };

    xdg.configFile."systemd/user/${unit}.service".force = true;
    xdg.configFile."user-tmpfiles.d/flow-agent-stack-forward.conf".text =
      "L %t/${forwarded} - - - - %t/${ordinary}\n";

    # Heartbeat, watcher, daemon and stable clients share exactly one place.
    criomosHome.flowHeartbeat.nexus = {
      configHome = xdg;
      clientDirectory = "${state}/current/bin";
    };

    home.activation.flowAgentStackPreflight = lib.hm.dag.entryBefore [
      "checkLinkTargets"
    ] legacyPreflight;

    home.activation.flowAgentStackBindings =
      lib.hm.dag.entryBetween
        [ "reloadSystemd" ]
        [ "linkGeneration" config.criomosHome.ownedDirectories.step ]
        ''
          (
            set -e
            runtimeRoot="/run/user/$(id -u)"
            if [[ -v DRY_RUN ]]; then
              echo "Verify or declare the Flow place, matched clients, and old ordinary socket forwarding."
              exit 0
            fi

            stage=$(mktemp -d -- ${q "${state}/.flow-bindings.XXXXXX"})
            trap 'rm -f -- "$stage/selector" "$stage/receipt" "$stage/place" "$stage/compiled" "$stage/current"; rmdir -- "$stage"' EXIT
            chmod 0700 "$stage"
            printf '{ %s }\n' ${q place} > "$stage/selector"
            printf '%s\n' ${q (toString data.promptReceiptMilliseconds)} > "$stage/receipt"
            printf '{ «%s» «%s» «%s» }\n' ${q place} "$runtimeRoot"/${q roots.runtimeHome} ${q state} > "$stage/place"
            ${configure}/bin/nexus-configure "Compile.{ «$stage/place» «$stage/compiled» }"

            ensurePlaceFile() {
              local source=$1 destination=$2
              if [[ -L $destination || ( -e $destination && ! -f $destination ) ]]; then
                errorEcho "AgentStack: unexpected kind at $destination"
                exit 1
              elif [[ -f $destination ]]; then
                if ! cmp -s -- "$source" "$destination"; then
                  errorEcho "AgentStack: existing place data differs at $destination"
                  exit 1
                fi
              else
                ${core}/install -m 0600 -- "$source" "$destination"
              fi
            }

            ensurePlaceFile "$stage/selector" ${q "${clientConfig}/flow-nexus.datom"}
            ensurePlaceFile "$stage/receipt" ${q "${compiledConfig}/flow-nexus-native-prompt-receipt-wait-ms.datom"}
            ensurePlaceFile "$stage/compiled" ${q "${compiledConfig}/flow-nexus.signal"}

            current=${q "${state}/current"}
            if [[ -L $current ]]; then
              case $(readlink -- "$current") in
                /nix/store/*) ;;
                *) errorEcho "AgentStack: current is not a link to a package."; exit 1 ;;
              esac
            elif [[ -e $current ]]; then
              errorEcho "AgentStack: current is not a symbolic link."
              exit 1
            fi
            if [[ ! -L $current || $(readlink -- "$current") != ${q "${runtime}"} ]]; then
              ${core}/ln -s -- ${q "${runtime}"} "$stage/current"
              ${core}/mv -T -- "$stage/current" "$current"
            fi

            forward="$runtimeRoot"/${q forwarded}
            target="$runtimeRoot"/${q ordinary}
            if [[ ! -e $forward && ! -L $forward ]]; then
              ${core}/ln -s -- "$target" "$forward"
            fi
            if [[ ! -L $forward || $(readlink -- "$forward") != "$target" ]]; then
              errorEcho "AgentStack: the old ordinary socket is not forwarded to the declared place."
              exit 1
            fi
          )
        '';
  };
}
