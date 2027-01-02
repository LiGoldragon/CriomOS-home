{ inputs, pkgs, ... }:
# Check the independent Flow probe and that Home does not own the usage heartbeat.
let
  inherit (pkgs) lib;
  plain = builtins.unsafeDiscardStringContext;
  hasInfix = infix: text: lib.hasInfix (plain infix) (plain text);
  hasPrefix = prefix: text: lib.hasPrefix (plain prefix) (plain text);
  text =
    value:
    if builtins.isList value then lib.concatStringsSep " " (map toString value) else toString value;
  mkHome = import ../flow-agent-stack/fixture.nix { inherit inputs pkgs; };
  enabled = mkHome {
    agentStack = true;
    extraModules = [
      {
        xdg.stateHome = "/home/fixture/alternate-state";
      }
    ];
  };
  disabled = mkHome { agentStack = false; };
  unitAbsent =
    config: name:
    !(config.systemd.user.services ? ${name}) && !(config.systemd.user.timers ? ${name});
  services = enabled.systemd.user.services;
  timers = enabled.systemd.user.timers;
  settings = builtins.fromJSON (
    plain enabled.xdg.configFile."flow-outside-watcher/config.json".text
  );
  stackClient = "${enabled.criomosHome.parallelFlow.clients}/bin/${enabled.criomosHome.flowCurrent.flow}";

  checks = [
    {
      ok =
        unitAbsent disabled "flow-outside-watcher"
        && services ? flow-outside-watcher
        && timers ? flow-outside-watcher;
      msg = "the watcher units must follow Horizon's AgentStack boolean";
    }
    {
      ok = !(disabled.home.activation ? flowHeartbeatHandMadeUnits);
      msg = "hand-made-unit removal present while the heartbeat is off";
    }
    {
      ok =
        text timers.flow-outside-watcher.Timer.OnCalendar == "*-*-* *:19,39,59:00"
        && text timers.flow-outside-watcher.Install.WantedBy == "timers.target";
      msg = "the outside watcher must preserve its timer";
    }
    {
      ok =
        unitAbsent enabled "field-operator-heartbeat"
        && lib.all (
          config:
          unitAbsent config "usage-heartbeat"
          && !(config.criomosHome.flowHeartbeat ? usage)
          && lib.all (package: lib.getName package != "codex-usage") config.home.packages
        ) [ enabled disabled ];
      msg = "Home must not declare a usage poll package, option or unit";
    }
    {
      ok =
        hasPrefix "${pkgs.python3}/bin/python3 -I " (text services.flow-outside-watcher.Service.ExecStart)
        && hasInfix "/watcher.py --config %h/.config/flow-outside-watcher/config.json run" (
          text services.flow-outside-watcher.Service.ExecStart
        )
        && text (services.flow-outside-watcher.Service.Environment or [ ]) == "";
      msg = "the outside watcher does not run watcher.py with its configuration, or sets an environment";
    }
    {
      ok =
        settings.systemd.onCalendar == "*-*-* *:19,39,59:00"
        && settings.helper.env.WATCHER_HERDR_BIN == plain "${enabled.criomosHome.parallelFlow.clients}/bin/herdr"
        && !(settings.helper.env ? WATCHER_XDG_CONFIG_HOME)
        && !(settings.helper.env ? WATCHER_HERDR_SESSION)
        && hasPrefix "/nix/store/" settings.helper.path
        && lib.elem (builtins.dirOf settings.helper.path) settings.outside.pathPrepend
        && !(settings ? operatorBeat)
        && !(settings.commands ? journalctl)
        && !(settings.panes ? operatorTitle)
        && settings.flow.probe == "MetaflowsWithIds"
        && settings.flow.okPrefix == "ListedWithIds."
        && settings.panes.directionTitle == "{ Main Direction System }"
        && settings.commands.flow == plain stackClient
        && hasInfix stackClient settings.outside.prompt
        && hasInfix stackClient settings.outside.testPrompt;
      msg = "the outside watcher must use AgentStack's Flow client without its retired operator beat";
    }
    {
      ok =
        enabled.home.activation ? flowHeartbeatHandMadeUnits
        && hasInfix "field-operator-heartbeat.timer" enabled.home.activation.flowHeartbeatHandMadeUnits.data
        && hasInfix "flow-outside-watcher/config.json" enabled.home.activation.flowHeartbeatHandMadeUnits.data;
      msg = "hand-made-unit removal missing while the heartbeat is on";
    }
  ];
  failures = lib.filter (check: !check.ok) checks;
in
if failures != [ ] then
  throw (lib.concatMapStringsSep "\n" (check: check.msg) failures)
else
  pkgs.runCommand "flow-heartbeat" { } ''
    grep -F -- '/flow/translator' ${stackClient}
    test -f ${../../modules/home/profiles/min/flow-heartbeat/watcher.py}
    test -x ${../../modules/home/profiles/min/flow-heartbeat/herdr-watch}
    ${pkgs.python3}/bin/python3 -B ${./next_route.py} \
      ${../../modules/home/profiles/min/flow-heartbeat/watcher.py} \
      ${pkgs.writeText "flow-heartbeat-config.json" (builtins.toJSON settings)}
    touch "$out"
  ''
