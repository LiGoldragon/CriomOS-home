# AgentStack's stable Flow shares main with the other Nexuses. Its old
# ordinary addresses and shared Herdr outlive the promotion.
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
  inherit (data)
    place
    legacyPlace
    previousPlace
    ;
  system = pkgs.stdenv.hostPlatform.system;
  home = config.home.homeDirectory;
  packages = inputs.${data.source}.packages.${system};
  runtime = packages.default;
  configure = packages.nexus-configure;
  herdr = config.criomosHome.herdrSessions.${legacyPlace};
  previousRoots = config.criomosHome.isolatedRoots.${previousPlace};
  curriculum = config.criomosHome.curriculumInstances.${place};
  privateCurriculum = import ./flow-agent-stack-curriculum.nix {
    inherit config data inputs lib pkgs;
  };
  unit = "flow-nexus-${lib.removePrefix "v" place}";
  stateRoot = "${config.xdg.stateHome}/nexus";
  state = "${stateRoot}/${place}";
  previousState = "${stateRoot}/${previousPlace}";
  xdg = config.xdg.configHome;
  clientConfig = "${xdg}/nexus";
  compiledConfig = "${clientConfig}/${place}";
  matrix = "${state}/${data.matrixFile}";
  previousBackupDirectory = "${previousRoots.stateHome}/${data.storeBackup.directory}";
  previousCurriculumLaunchFile =
    "${config.xdg.stateHome}/${data.curriculum.previousStateSubdirectory}/${data.curriculum.previousLaunchEnvironment}";
  runtimeHome = "nexus/${place}";
  aliasRoots = map (name: "nexus/${name}") (builtins.attrNames data.socketAliases);
  aliases = lib.concatLists (
    lib.mapAttrsToList (
      name: map (socket: {
        from = "nexus/${name}/${socket}";
        to = "${runtimeHome}/${socket}";
      })
    ) data.socketAliases
  );
  q = lib.escapeShellArg;
  core = "${pkgs.coreutils}/bin";
  # The v0670 Herdr server is no prerequisite: the daemon reaches Home's
  # plain Herdr, and the cutover stops v0670 on its own.
  prerequisites = [ "${curriculum.unit}.service" ];
  stableClients = pkgs.symlinkJoin {
    name = "flow-agent-stack-clients-${place}";
    paths = map (
      client:
      pkgs.writeShellScriptBin client ''
        export XDG_CONFIG_HOME=${q xdg}
        exec ${q "${state}/current/bin/${client}"} "$@"
      ''
    ) (lib.attrValues data.clients);
  };
in
{
  config = lib.mkIf (builtins.elem data.capability user.capabilities) {
    criomosHome.herdr = {
      extraCodexExecutables = [
        config.criomosHome.flow0670.nexusConfiguration.codexEndpoints.next.clientPath
      ];
      paneZsh.enable = data.herdrPaneZsh;
    };
    criomosHome.nexusPlaces.places = [
      place
      data.candidatePlace
    ];
    criomosHome.curriculumInstances.${place} = privateCurriculum;
    # The bare curriculum client and the Primary skills follow this Curriculum.
    criomosHome.curriculum.instance = place;

    # Preserve the old client configuration and roots; running threads
    # still hold paths into this state directory.
    criomosHome.isolatedRoots.${previousPlace} = {
      home = "${previousState}/${data.executionHome}";
      configHome = "${xdg}/nexus-${previousPlace}";
      stateHome = previousState;
      runtimeHome = "nexus/${previousPlace}";
      variables.CLAUDE_CONFIG_DIR = "${home}/.claude";
      path = [
        "${herdr.package}/bin"
        "${config.criomos.corePackages.flowId}/bin"
      ];
    };

    criomosHome.ownedDirectories.absolute = [
      clientConfig
      compiledConfig
      previousBackupDirectory
    ];
    criomosHome.ownedDirectories.runtime = aliasRoots;

    # Keep the old backup and the old private Curriculum's records input
    # until the separate retirement. The main Matrix needs no backup option.
    xdg.configFile."user-tmpfiles.d/${data.storeBackup.tmpfiles}".text =
      "d ${previousBackupDirectory} ${data.storeBackup.mode} - - -\n";
    home.file.flowAgentStackCurriculumRecords = {
      target = lib.removePrefix "${home}/" previousCurriculumLaunchFile;
      text = "CURRICULUM_RECORDS_DIR=${q "${home}/${data.curriculum.recordsDirectory}"}\n";
    };

    systemd.user.services.${unit} = {
      Unit = {
        Description = "Flow Nexus at ${place}";
        Wants = prerequisites;
        After = prerequisites ++ [ config.criomosHome.nexusPlaces.unit ];
      };
      Service = {
        Type = "notify";
        NotifyAccess = "main";
        UMask = "0077";
        WorkingDirectory = state;
        MemoryMax = data.memoryMax;
        MemorySwapMax = data.memorySwapMax;
        Restart = "no";
        # The steady-state service cannot silently start on an empty Matrix.
        ExecStartPre = [
          "${core}/test -f ${matrix}"
          "${core}/test ! -L ${matrix}"
        ];
        # li's ordinary environment, from the user manager (ggkt), with Flow's
        # own state and runtime roots until Flow takes them from its own
        # configuration, and Home's Herdr first on the user manager's PATH,
        # which systemd expands.
        Environment = [
          "XDG_STATE_HOME=${state}"
          "XDG_RUNTIME_DIR=%t/${runtimeHome}"
        ];
        ExecStart = lib.concatStringsSep " " [
          "${core}/env"
          "PATH=${config.criomosHome.herdr.package}/bin:\${PATH}"
          "${runtime}/bin/flow-nexus-daemon"
          place
        ];
      };
      Install.WantedBy = [ "default.target" ];
    };

    criomosHome.flowCurrent = {
      directory = "${stableClients}/bin";
      flow = data.clients.ordinary;
      flowMeta = data.clients.meta;
    };

    xdg.configFile."nexus/${data.clientSelector}".text = "{ ${place} }\n";
    xdg.configFile."user-tmpfiles.d/${data.forwardingTmpfiles}".text = lib.concatMapStrings (
      alias: "L %t/${alias.from} - - - - %t/${alias.to}\n"
    ) aliases;

    # Heartbeat, watcher, daemon and stable clients share exactly one place.
    criomosHome.flowHeartbeat.nexus = {
      configHome = xdg;
      clientDirectory = "${state}/current/bin";
      journalIdentifier = "field-operator-heartbeat-${place}";
    };

    home.activation.flowAgentStackBindings =
      lib.hm.dag.entryBetween
        [ "reloadSystemd" ]
        [ "linkGeneration" config.criomosHome.ownedDirectories.step ]
        ''
          (
            set -e
            runtimeRoot="/run/user/$(id -u)"
            if [[ -v DRY_RUN ]]; then
              echo "Verify or declare the Flow place, matched clients, and old socket aliases."
              exit 0
            fi

            stage=$(mktemp -d -- ${q "${state}/.flow-bindings.XXXXXX"})
            trap 'rm -f -- "$stage/receipt" "$stage/backup" "$stage/place" "$stage/compiled" "$stage/current"; rmdir -- "$stage"' EXIT
            chmod 0700 "$stage"
            printf '%s\n' ${q (toString data.promptReceiptMilliseconds)} > "$stage/receipt"
            printf '«%s»\n' ${q previousBackupDirectory} > "$stage/backup"
            printf '{ «%s» «%s» «%s» }\n' ${q place} "$runtimeRoot"/${q runtimeHome} ${q state} > "$stage/place"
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

            ensurePlaceFile "$stage/backup" ${q "${compiledConfig}/${data.storeBackup.declaration}"}
            ensurePlaceFile "$stage/receipt" ${q "${compiledConfig}/${data.promptReceiptFile}"}
            ensurePlaceFile "$stage/compiled" ${q "${compiledConfig}/${data.placeFile}"}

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

            ensureAlias() {
              local forward="$runtimeRoot/$1" target="$runtimeRoot/$2"
              if [[ ! -e $forward && ! -L $forward ]]; then
                ${core}/ln -s -- "$target" "$forward"
              fi
              if [[ ! -L $forward || $(readlink -- "$forward") != "$target" ]]; then
                errorEcho "AgentStack: the old socket is not forwarded to the declared place: $forward"
                exit 1
              fi
            }
            ${lib.concatMapStringsSep "\n" (alias: "ensureAlias ${q alias.from} ${q alias.to}") aliases}
          )
        '';
  };
}
