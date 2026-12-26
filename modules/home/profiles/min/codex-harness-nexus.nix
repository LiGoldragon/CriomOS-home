{
  config,
  inputs,
  lib,
  pkgs,
  user,
  ...
}:
let
  cfg = config.criomosHome.codexHarness;
  data = lib.importJSON ./codex-harness-nexus.json;
  flow = lib.importJSON ./flow-agent-stack.json;
  plain = config.criomosHome.codexPlain;
  places = config.criomosHome.nexusPlaces;
  sizeAtLeast = (import ../../../../lib/horizon-user.nix { inherit lib; }).sizeAtLeast user.size;
  system = pkgs.stdenv.hostPlatform.system;
  inherit (inputs.codex-harness-nexus.packages.${system}) pair cli;
  launcher = lib.getExe' pair data.launcher;
  meta = lib.getExe' cli data.metaClient;
  runtime = "%t/nexus/${cfg.place}";
  state = "%S/nexus/${cfg.place}";
  datomString = import ../../../../lib/datom-string-shell.nix;
  launch = pkgs.writeShellScript "launch-codex-harness-pair" ''
    set -eu
    ${datomString}
    exec ${launcher} "{ ${cfg.place} $(datom_string "$1") $(datom_string "$2") }"
  '';
  socket = suffix: "${data.component}${suffix}.sock";
  publicSocket = socket "";
  configurationSockets = map socket data.configurationSocketSuffixes;
  sockets = configurationSockets ++ [ publicSocket ];
  readiness = "${lib.getExe pkgs.python3} ${../../../../lib/codex-harness-deployment/socket-readiness.py}";
  configure = pkgs.writeShellScript "configure-codex-harness-pair" ''
    set -eu
    ${datomString}
    datom_paths() {
      printf '['
      if [ "$#" -gt 0 ]; then
        for value; do
          printf ' %s' "$(datom_string "$value")"
        done
        printf ' '
      fi
      printf ']'
    }
    for socket in ${lib.escapeShellArgs configurationSockets}; do
      ${readiness} wait "$1/$socket"
    done
    apply() {
      answer=$(${meta} "$1")
      case "$answer" in
        Configured.*) ;;
        *) printf '%s\n' "$1: $answer" >&2; exit 1 ;;
      esac
    }
    apply "Configure.FlowsRoot.$(datom_string ${lib.escapeShellArg cfg.flowsRoot})"
    apply "Configure.IdentityProducer.$(datom_string ${lib.escapeShellArg cfg.identityProducer})"
    apply "Configure.SessionsDirectories.$(datom_paths ${lib.escapeShellArgs cfg.sessionsDirectories})"
    apply "Configure.ThreadDatabases.$(datom_paths ${lib.escapeShellArgs cfg.threadDatabases})"
    apply "Configure.SubscriberCapacity.${toString cfg.subscriberCapacity}"
    ${readiness} wait "$1/${publicSocket}"
  '';
  absolutePath = lib.types.strMatching "/[^«»\n\r]*";
  sessionHomes = lib.optional plain.enable plain.homeDirectory;
in
{
  options.criomosHome.codexHarness = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = config.criomosHome.flowAgentStack.enable;
      description = "Run the Codex Harness Nexus and its matching translator as one pair.";
    };
    place = lib.mkOption {
      type = lib.types.strMatching "[a-z][a-z0-9-]*";
      default = data.place;
      description = "The declared Nexus place used by the pair and its clients.";
    };
    flowsRoot = lib.mkOption {
      type = absolutePath;
      default = "${config.home.homeDirectory}/${flow.curriculum.recordsDirectory}";
      description = "The flows root supplied to the identity producer.";
    };
    identityProducer = lib.mkOption {
      type = absolutePath;
      default = "${config.criomos.corePackages.flowId}/bin/flow-id";
      description = "Executable that claims a Codex session's Flow identity.";
    };
    sessionsDirectories = lib.mkOption {
      type = lib.types.listOf absolutePath;
      default = map (home: "${home}/${data.sessionsDirectory}") sessionHomes;
      description = "The Codex rollout directories watched by the Nexus.";
    };
    threadDatabases = lib.mkOption {
      type = lib.types.listOf absolutePath;
      default = map (home: "${home}/${data.threadDatabase}") sessionHomes;
      description = "The read-only Codex thread databases used for rollout lookup.";
    };
    subscriberCapacity = lib.mkOption {
      type = lib.types.ints.positive;
      default = data.subscriberCapacity;
      description = "Capacity of each subscription published by the Nexus.";
    };
    restartDelay = lib.mkOption {
      type = lib.types.str;
      default = data.restartDelay;
      description = "Delay before restarting the pair after a failure.";
    };
    startupTimeout = lib.mkOption {
      type = lib.types.str;
      default = data.startupTimeout;
      description = "Systemd deadline for pair startup and configuration.";
    };
  };

  config = lib.mkIf (sizeAtLeast "Min" && cfg.enable) {
    assertions = [
      {
        assertion = lib.elem cfg.place places.places;
        message = "The Codex Harness place must be declared in criomosHome.nexusPlaces.places.";
      }
    ];

    xdg.configFile."nexus/${data.component}.datom".text = "{ ${cfg.place} }\n";
    home.packages = [ cli ];

    # Hook ownership belongs to the Nexus. Starting it does not configure an
    # installation, migrate commands in hooks.json, or change Codex trust.
    systemd.user.services.${data.unit} = {
      Unit = {
        Description = "Codex Harness Nexus ${data.version} pair";
        After = [ places.unit ];
      };
      Service = {
        Type = "exec";
        UMask = "0077";
        Restart = "on-failure";
        RestartSec = cfg.restartDelay;
        TimeoutStartSec = cfg.startupTimeout;
        Environment = [
          "XDG_CONFIG_HOME=${config.xdg.configHome}"
          "XDG_RUNTIME_DIR=%t"
          "XDG_STATE_HOME=%S"
        ];
        ExecStartPre = "${readiness} clear ${
          lib.concatMapStringsSep " " (name: "${runtime}/${name}") sockets
        }";
        ExecStart = "${launch} ${lib.escapeShellArgs [ runtime state ]}";
        ExecStartPost = "${configure} ${runtime}";
      };
      Install.WantedBy = [ "default.target" ];
    };
  };
}
