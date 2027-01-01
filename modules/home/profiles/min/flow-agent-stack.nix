# AgentStack's stable Flow shares main with the other Nexuses. Its old
# ordinary addresses and shared Herdr outlive the promotion.
{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  data = builtins.fromJSON (builtins.readFile ./flow-agent-stack.json);
  cfg = config.criomosHome.flowAgentStack;
  inherit (data)
    place
    previousPlace
    ;
  system = pkgs.stdenv.hostPlatform.system;
  home = config.home.homeDirectory;
  packages = inputs.${data.source}.packages.${system};
  runtime = packages.default;
  userRuntime = import ../../../../lib/user-runtime-activation.nix;
  configure = packages.nexus-configure;
  compatibilityHerdr = config.criomosHome.flow0670.compatibilityHerdrPackage;
  previousRoots = config.criomosHome.isolatedRoots.${previousPlace};
  curriculum = config.criomosHome.curriculumInstances.${place};
  inherit (data.curriculum) ordinaryClient;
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
  ) ++ [
    {
      from = "${runtimeHome}/${ordinaryClient.socket}";
      to = "${builtins.dirOf curriculum.socket}/${ordinaryClient.socket}";
    }
  ];
  q = lib.escapeShellArg;
  core = "${pkgs.coreutils}/bin";
  prerequisites = [ "${curriculum.unit}.service" ];
  inherit (data) herdrLogin;
  herdrServer = pkgs.writeText herdrLogin.unit ''
    [Unit]
    Description=${herdrLogin.description}
    After=${lib.concatStringsSep " " herdrLogin.after}

    [Service]
    Type=exec
    ExecStart=${config.criomosHome.herdr.package}/bin/herdr server
  '';
  # A packaged unit lives in XDG data, outside sd-switch's generation scan.
  # It has the transient unit's name: the running server keeps its panes,
  # and a fresh graphical session with no transient uses the declared one.
  herdrLoginUnits = pkgs.linkFarm "herdr-default-login-units" [
    { name = "share/systemd/user/${herdrLogin.unit}"; path = herdrServer; }
    { name = "share/systemd/user/${herdrLogin.target}.wants/${herdrLogin.unit}"; path = herdrServer; }
  ];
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
  imports = [
    ./flow-agent-stack-enable.nix
    ./flow-heartbeat.nix
  ];

  options.criomosHome.flowAgentStack = {
    clientDirectory = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = "${stableClients}/bin";
      description = "Directory of the configured ordinary and meta Flow client wrappers.";
    };
  };

  config = lib.mkIf cfg.enable {
    criomosHome.herdr = {
      extraCodexExecutables = [
        config.criomosHome.flow0670.nexusConfiguration.codexEndpoints.next.clientPath
      ]
      ++ config.criomosHome.codexSharedLanes.clientExecutables;
      onboarding = data.herdrOnboarding;
    };
    systemd.user.packages = [ herdrLoginUnits ];
    criomosHome.nexusPlaces.places = [
      place
      data.candidatePlace
    ];
    criomosHome.curriculumInstances.${place} = privateCurriculum.instance;
    systemd.user.services.${curriculum.unit} = {
      Unit.X-SwitchMethod = "keep-old";
      Service.ExecStartPre = [
        (toString privateCurriculum.seedDeployment)
        privateCurriculum.rootStorePaths
      ];
    };
    xdg.configFile."nexus/${place}/${data.curriculum.pair.frontMatterFile}".source =
      privateCurriculum.authoredFrontMatter;
    criomosHome.curriculum.client = pkgs.runCommand "curriculum-${place}-client" { } ''
      mkdir -p "$out/bin"
      ln -s ${curriculum.package}/bin/${ordinaryClient.executable} "$out/bin/${ordinaryClient.executable}"
    '';
    xdg.configFile."nexus/${ordinaryClient.selector}".text = "{ ${place} }\n";
    criomosHome.contextSkills.sources = map (source: {
      inherit (source) name;
      repository = curriculum.${source.instanceRepository};
      ref = data.curriculum.contextRef;
    }) data.curriculum.skillSources;

    # Preserve the old client configuration and roots; running threads
    # still hold paths into this state directory.
    criomosHome.isolatedRoots.${previousPlace} = {
      home = "${previousState}/${data.executionHome}";
      configHome = "${xdg}/nexus-${previousPlace}";
      stateHome = previousState;
      runtimeHome = "nexus/${previousPlace}";
      variables.CLAUDE_CONFIG_DIR = "${home}/.claude";
      path = [
        "${compatibilityHerdr}/bin"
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
        # Home adopts the executable already serving through the runtime drop-in.
        X-SwitchMethod = "keep-old";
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
        # Herdr uses the user manager's normal configuration and default
        # session. Flow keeps its own Matrix and Runtime paths.
        Environment = [
          "XDG_STATE_HOME=${state}"
          "XDG_RUNTIME_DIR=%t/${runtimeHome}"
        ] ++ data.allocatorEnvironment;
        ExecStart = lib.concatStringsSep " " [
          "${core}/env"
          "PATH=${config.criomosHome.herdr.package}/bin:\${PATH}"
          "${runtime}/bin/flow-nexus-daemon"
          place
        ];
      };
      # Declared but not pulled in at login during the observation period.
    };

    # The operator hands the stable link over after both old processes stop.
    criomosHome.flowCurrent = {
      directory = cfg.clientDirectory;
      flow = data.clients.ordinary;
      flowMeta = data.clients.meta;
    };

    xdg.configFile."nexus/${data.clientSelector}".text = "{ ${place} }\n";
    # A disabled place can still have a wants link left by an older Home.
    # Mask that retired service at user-unit precedence before user login.
    xdg.configFile."systemd/user/${data.retiredFlowService}" = {
      source = config.lib.file.mkOutOfStoreSymlink "/dev/null";
      force = true;
    };
    xdg.configFile."user-tmpfiles.d/${data.forwardingTmpfiles}".text = lib.concatMapStrings (
      alias: "L %t/${alias.from} - - - - %t/${alias.to}\n"
    ) aliases;

    home.activation.flowAgentStackBindings =
      lib.hm.dag.entryBetween
        [ "reloadSystemd" ]
        [ "linkGeneration" config.criomosHome.ownedDirectories.step ]
        ''
          (
            set -e
            ${userRuntime.root}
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
            # Never overwrite a live route during this first activation.
            # The final sweep still speaks the old protocol. After the two
            # stops the operator replaces this link atomically. A fresh
            # state with no link starts on the only place with a login edge.
            if [[ ! -L $current ]]; then
              ${core}/ln -s -- ${q (toString config.criomosHome.parallelFlow.clients)} "$stage/current"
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
            # Before first login, user tmpfiles applies these same aliases.
            ${userRuntime.whenAvailable (
              lib.concatMapStringsSep "\n" (alias: "ensureAlias ${q alias.from} ${q alias.to}") aliases
            )}
          )
        '';
  };
}
