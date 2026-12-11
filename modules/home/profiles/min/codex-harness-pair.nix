# Codex Harness Nexus 0.7.0, line A: the Nexus daemon and its translator,
# started together by the one pair launcher, codex-harness-pair, with its
# Place. The launcher starts both, hands each its bootstrap and ends them
# together; one unit therefore serves the whole pair.
#
# Every setting is sent from ExecStartPost, through the meta CLI, once the
# Nexus's meta socket and both translator sockets are bound; every answer
# must be Configured. The Nexus's public socket follows a ready configuration.
# The Nexus installs its hooks into each Codex home's hooks.json itself and
# records their trust through `codex app-server`; this module writes neither.
#
# The CLIs and the hook client find their place in
# $XDG_CONFIG_HOME/nexus/codex-harness.datom. The place's directories are
# declared once by nexus-places.nix.
#
# The defaults are data, in codex-harness-pair.json. The flows root is the
# one the Flow agent stack gives Curriculum as its records directory
# (flow-agent-stack.json); the thread databases are each Codex home's own
# thread database, named by the Codex state file in the data.
{
  config,
  inputs,
  lib,
  pkgs,
  user,
  ...
}:
let
  cfg = config.criomosHome.codexHarnessPair;
  data = lib.importJSON ./codex-harness-pair.json;
  flowAgentStack = lib.importJSON ./flow-agent-stack.json;
  plain = config.criomosHome.codexPlain;
  lineB = config.criomosHome.codexHarness;
  places = config.criomosHome.nexusPlaces;
  sizeAtLeast = (import ../../../../lib/horizon-user.nix { inherit lib; }).sizeAtLeast user.size;
  system = pkgs.stdenv.hostPlatform.system;
  packages = inputs.codex-harness-nexus-070.packages.${system};
  pair = packages.pair;
  translator = packages.codex-harness-translator;
  unit = data.unit;
  # The Component's name, which names its sockets and its CLI configuration.
  component = data.component;
  runtime = "%t/nexus/${cfg.place}";
  state = "%S/nexus/${cfg.place}";
  place = lib.escapeShellArg "{ «${cfg.place}» «${runtime}» «${state}» }";
  deployment = ../../../../lib/codex-harness-deployment;
  readiness = "${pkgs.python3}/bin/python3 ${deployment}/socket-readiness.py";
  socketNames = suffixes: map (suffix: "${component}${suffix}.sock") suffixes;
  # The Nexus binds its public socket only once its configuration is ready;
  # the configuration waits for the other three.
  configurationSockets = socketNames [ "-meta" "-translator" "-meta-translator" ];
  text = value: "«${value}»";
  paths = values: if values == [ ] then "[]" else "[ ${lib.concatMapStringsSep " " text values} ]";
  settings = [
    "Configure.TextBudget.{ ${toString cfg.textBudget.nodeLimit} ${toString cfg.textBudget.depthLimit} }"
    "Configure.FlowsRoot.${text cfg.flowsRoot}"
    "Configure.IdentityProducer.${text cfg.identityProducer}"
    "Configure.SessionsDirectories.${paths cfg.sessionsDirectories}"
    "Configure.ThreadDatabases.${paths cfg.threadDatabases}"
    "Configure.SubscriberCapacity.${toString cfg.subscriberCapacity}"
    # Hooks first: with the client, the homes and the executable set, each
    # hook setting installs, so a fresh Memory installs once, at the last.
    "Configure.Hooks.${paths cfg.hooks}"
    "Configure.HookClient.${text cfg.hookClient}"
    "Configure.CodexHomes.${paths cfg.codexHomes}"
    "Configure.CodexExecutable.${text cfg.codexExecutable}"
  ];
  configure = pkgs.writeShellScript "configure-codex-harness-pair" ''
    set -eu
    for socket in ${lib.escapeShellArgs configurationSockets}; do
      ${readiness} wait "$1/$socket"
    done

    apply() {
      actual="$(${translator}/bin/codex-harness-meta "$1")"
      case "$actual" in
        Configured.*) ;;
        *)
          echo "Codex Harness configuration was refused: $1" >&2
          printf '%s\n' "$actual" >&2
          exit 1
          ;;
      esac
    }
    ${lib.concatMapStringsSep "\n" (setting: "apply ${lib.escapeShellArg setting}") settings}
  '';
  absolutePath = lib.types.strMatching "/[^«»\n\r]*";
  hookNames = data.hooks;
in
{
  options.criomosHome.codexHarnessPair = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Serve Codex Harness Nexus 0.7.0 and its translator, started together by codex-harness-pair.";
    };
    place = lib.mkOption {
      type = lib.types.strMatching "[a-z][a-z0-9-]*";
      default = data.place;
      description = "The declared Nexus place used by the pair and all clients.";
    };
    textBudget = {
      nodeLimit = lib.mkOption {
        type = lib.types.ints.positive;
        default = data.textBudget.nodeLimit;
        description = "TextBudget node limit kept by the Nexus; by default the pair launcher's own bootstrap limit.";
      };
      depthLimit = lib.mkOption {
        type = lib.types.ints.positive;
        default = data.textBudget.depthLimit;
        description = "TextBudget depth limit kept by the Nexus; by default the pair launcher's own bootstrap limit.";
      };
    };
    flowsRoot = lib.mkOption {
      type = absolutePath;
      default = "${config.home.homeDirectory}/${flowAgentStack.curriculum.recordsDirectory}";
      defaultText = lib.literalExpression ''"''${config.home.homeDirectory}/''${(lib.importJSON ./flow-agent-stack.json).curriculum.recordsDirectory}"'';
      description = "The flows root the identity producer claims a Codex session's flow in (--flows-root).";
    };
    identityProducer = lib.mkOption {
      type = absolutePath;
      default = "${config.criomos.corePackages.flowId}/bin/flow-id";
      defaultText = lib.literalExpression ''"''${config.criomos.corePackages.flowId}/bin/flow-id"'';
      description = "The executable the translator runs to claim a Codex session's flow identity.";
    };
    codexHomes = lib.mkOption {
      type = lib.types.listOf absolutePath;
      default = lib.optional plain.enable plain.homeDirectory;
      defaultText = lib.literalExpression "lib.optional config.criomosHome.codexPlain.enable config.criomosHome.codexPlain.homeDirectory";
      description = "The Codex homes (CODEX_HOME) the Nexus installs its hooks into.";
    };
    sessionsDirectories = lib.mkOption {
      type = lib.types.listOf absolutePath;
      default = map (home: "${home}/sessions") cfg.codexHomes;
      defaultText = lib.literalExpression ''map (home: "''${home}/sessions") codexHomes'';
      description = "The Codex sessions directories whose rollouts the Nexus watches.";
    };
    threadDatabases = lib.mkOption {
      type = lib.types.listOf absolutePath;
      default = map (home: "${home}/${data.threadDatabase}") cfg.codexHomes;
      defaultText = lib.literalExpression ''map (home: "''${home}/''${(lib.importJSON ./codex-harness-pair.json).threadDatabase}") codexHomes'';
      description = "Read-only Codex thread databases used to locate a rollout absent from the hook, in order; empty asks none.";
    };
    subscriberCapacity = lib.mkOption {
      type = lib.types.ints.positive;
      default = data.subscriberCapacity;
      description = "Capacity of each subscription the Nexus publishes.";
    };
    hooks = lib.mkOption {
      type = lib.types.listOf (lib.types.enum hookNames);
      default = hookNames;
      description = "The Codex hooks the Nexus installs into each Codex home.";
    };
    hookClient = lib.mkOption {
      type = absolutePath;
      default = "${translator}/bin/codex-harness-hook";
      defaultText = lib.literalExpression ''"''${inputs.codex-harness-nexus-070.packages.<system>.codex-harness-translator}/bin/codex-harness-hook"'';
      description = "The hook client Codex runs at each installed hook.";
    };
    codexExecutable = lib.mkOption {
      type = absolutePath;
      default = "${plain.package}/bin/codex";
      defaultText = lib.literalExpression ''"''${config.criomosHome.codexPlain.package}/bin/codex"'';
      description = "The codex whose app server records the installed hooks' trust.";
    };
    restartDelay = lib.mkOption {
      type = lib.types.str;
      default = data.restartDelay;
      description = "Delay after failure before the pair is restarted.";
    };
    startupTimeout = lib.mkOption {
      type = lib.types.str;
      default = data.startupTimeout;
      description = "Systemd deadline for the sockets and the whole configuration, hook installation included.";
    };
  };

  config = lib.mkIf (sizeAtLeast "Min" && cfg.enable) {
    assertions = [
      {
        assertion = lib.elem cfg.place places.places;
        message = "The Codex Harness pair place must be declared in criomosHome.nexusPlaces.places.";
      }
      {
        assertion = lib.length (lib.unique cfg.hooks) == lib.length cfg.hooks;
        message = "Each Codex Harness pair hook must be named once.";
      }
      {
        assertion = !lineB.enable;
        message = "criomosHome.codexHarnessPair (0.7.0) and criomosHome.codexHarness (0.4.0) cannot be enabled together: the 0.4.0 module writes hooks into the same Codex home.";
      }
    ];
    xdg.configFile."nexus/${component}.datom".text = "{ ${cfg.place} }\n";
    systemd.user.services.${unit} = {
      Unit = {
        Description = "Codex Harness Nexus 0.7.0 pair at ${cfg.place}";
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
        ExecStart = "${pair}/bin/codex-harness-pair ${place}";
        ExecStartPost = "${configure} ${runtime}";
      };
      Install.WantedBy = [ "default.target" ];
    };
  };
}
