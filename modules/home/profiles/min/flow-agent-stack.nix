# The shared terminals, Curriculum, app-server path and ordinary clients.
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
  home = config.home.homeDirectory;
  compatibilityHerdr = config.criomosHome.flow0670.compatibilityHerdrPackage;
  curriculum = config.criomosHome.curriculumInstances.${place};
  inherit (data.curriculum) ordinaryClient;
  privateCurriculum = import ./flow-agent-stack-curriculum.nix {
    inherit
      config
      data
      inputs
      lib
      pkgs
      ;
  };
  stateRoot = "${config.xdg.stateHome}/nexus";
  state = "${stateRoot}/${place}";
  previousState = "${stateRoot}/${previousPlace}";
  xdg = config.xdg.configHome;
  previousCurriculumLaunchFile = "${config.xdg.stateHome}/${data.curriculum.previousStateSubdirectory}/${data.curriculum.previousLaunchEnvironment}";
  runtimeHome = "nexus/${place}";
  curriculumSocket = "${builtins.dirOf curriculum.socket}/${ordinaryClient.socket}";
  q = lib.escapeShellArg;
  core = "${pkgs.coreutils}/bin";
  clients = config.criomosHome.parallelFlow.clients;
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
    {
      name = "share/systemd/user/${herdrLogin.unit}";
      path = herdrServer;
    }
    {
      name = "share/systemd/user/${herdrLogin.target}.wants/${herdrLogin.unit}";
      path = herdrServer;
    }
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
    ./herdr-session.nix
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

    # Retain the shared app server’s original roots.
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

    criomosHome.ownedDirectories.absolute = [ state ];
    home.file.flowAgentStackCurriculumRecords = {
      target = lib.removePrefix "${home}/" previousCurriculumLaunchFile;
      text = "CURRICULUM_RECORDS_DIR=${q "${home}/${data.curriculum.recordsDirectory}"}\n";
    };

    # Bookmarked paths and the app servers share the same entry point.
    criomosHome.flowCurrent = {
      directory = cfg.clientDirectory;
      flow = data.clients.ordinary;
      flowMeta = data.clients.meta;
    };

    # A disabled place can still have a wants link left by an older Home.
    # Mask that retired service at user-unit precedence before user login.
    xdg.configFile."systemd/user/${data.retiredFlowService}" = {
      source = config.lib.file.mkOutOfStoreSymlink "/dev/null";
      force = true;
    };
    xdg.configFile."user-tmpfiles.d/${data.forwardingTmpfiles}".text =
      "L %t/${runtimeHome}/${ordinaryClient.socket} - - - - %t/${curriculumSocket}\n";

    home.activation.flowAgentStackBindings =
      lib.hm.dag.entryBetween
        [ "reloadSystemd" ]
        [ "linkGeneration" config.criomosHome.ownedDirectories.step ]
        ''
          (
            set -e
            if [[ -n ''${DRY_RUN:-} ]]; then
              echo "Bind the stable clients to ${config.criomosHome.parallelFlow.name}."
              exit 0
            fi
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
            if [[ ! -L $current || $(readlink -- "$current") != ${q (toString clients)} ]]; then
              stage=$(mktemp -d -- ${q "${state}/.flow-bindings.XXXXXX"})
              trap 'rm -f -- "$stage/current"; rmdir -- "$stage"' EXIT
              ${core}/ln -s -- ${q (toString clients)} "$stage/current"
              ${core}/mv -T -- "$stage/current" "$current"
            fi
          )
        '';
  };
}
