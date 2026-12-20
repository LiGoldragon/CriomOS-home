{ inputs, pkgs, ... }:
# Check the usage poll and independent Flow probe without making a live beat.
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
        criomos.corePackages.codex = codexFixture;
        criomosHome.flowHeartbeat.usage.startTimeoutSeconds = 45;
      }
    ];
  };
  disabled = mkHome { agentStack = false; };
  startDeadlineAccepted = startTimeoutSeconds:
    (builtins.tryEval (mkHome {
      agentStack = false;
      extraModules = [
        { criomosHome.flowHeartbeat.usage = { inherit startTimeoutSeconds; }; }
      ];
    }).criomosHome.flowHeartbeat.usage.startTimeoutSeconds).success;
  units = [
    "usage-heartbeat"
    "flow-outside-watcher"
  ];
  declared =
    config:
    lib.filter (
      name: config.systemd.user.services ? ${name} || config.systemd.user.timers ? ${name}
    ) units;
  services = enabled.systemd.user.services;
  timers = enabled.systemd.user.timers;
  settings = builtins.fromJSON (
    plain enabled.xdg.configFile."flow-outside-watcher/config.json".text
  );
  stackClient = "${enabled.criomosHome.flowAgentStack.clientDirectory}/${enabled.criomosHome.flowCurrent.flow}";
  codexUsage = lib.findFirst (
    package: lib.getName package == "codex-usage"
  ) null enabled.home.packages;
  packageUsageHeartbeat =
    codexUsage:
    pkgs.callPackage ../../modules/home/profiles/min/flow-heartbeat/usage-heartbeat.nix {
      inherit codexUsage;
    };
  usageHeartbeat = packageUsageHeartbeat codexUsage;
  hungCodexHeartbeat = packageUsageHeartbeat (pkgs.writeShellScriptBin "codex-usage" ''
    printf '%s\n' hang >> "$HEARTBEAT_CODEX_CALLS"
    trap "" TERM
    exec ${pkgs.coreutils}/bin/sleep 5
  '');
  usageStart = lib.concatMapStringsSep " " (arg: ''"${arg}"'') [
    (lib.getExe usageHeartbeat)
    "--config"
    "/home/fixture/primary/flows/heartbeat/usage-heartbeat.conf"
    "--flow"
    stackClient
    "--start-timeout-seconds"
    "45"
    "--codex"
    codex
  ];
  flowFixture = pkgs.writeShellScript "flow-notice-fixture" ''
    printf '%s\n' "$@" >> "$HEARTBEAT_NOTICE_ATTEMPTS"
    case "''${HEARTBEAT_NOTICE_OUTCOME:-accept}" in
      fail) exit 7 ;;
      refuse) echo 'Down.{ Direction System }'; exit 0 ;;
      hang)
        trap "" TERM
        exec ${pkgs.coreutils}/bin/sleep 30
        ;;
    esac
    printf '%s\n' "$@" > "$HEARTBEAT_NOTICE"
    echo 'SendAccepted.{ fixture 1 Queued }'
  '';
  codexFixture = pkgs.writeShellScriptBin "codex" ''
    set -eu
    test "$1" = app-server
    IFS= read -r initialize
    IFS= read -r initialized
    IFS= read -r usage
    if [ -n "''${HEARTBEAT_CODEX_CALLS:-}" ]; then
      printf '%s\n' read >> "$HEARTBEAT_CODEX_CALLS"
    fi
    ${pkgs.jq}/bin/jq -nec --argjson initialize "$initialize" --argjson initialized "$initialized" --argjson usage "$usage" '
      select($initialize.method == "initialize" and $initialized.method == "initialized" and $usage.method == "account/rateLimits/read") |
      {jsonrpc:"2.0", id:2, result:{
        rateLimits:{fixture:true,planType:"fixture",primary:{usedPercent:27,resetsAt:10000}},
        ordinaryUsageAllowed:true}}'
  '';
  codex = lib.getExe' codexFixture "codex";

  checks = [
    {
      ok = declared disabled == [ ] && declared enabled == units;
      msg = "the heartbeat units must follow Horizon's AgentStack boolean";
    }
    {
      ok = !(disabled.home.activation ? flowHeartbeatHandMadeUnits);
      msg = "hand-made-unit removal present while the heartbeat is off";
    }
    {
      ok =
        startDeadlineAccepted 1
        && startDeadlineAccepted 9223372036854
        && !(startDeadlineAccepted 0)
        && !(startDeadlineAccepted 9223372036855);
      msg = "the unit start deadline must stay within the supported positive duration";
    }
    {
      ok =
        text timers.usage-heartbeat.Timer.OnCalendar == "*-*-* *:00/10:00"
        && text timers.flow-outside-watcher.Timer.OnCalendar == "*-*-* *:19,39,59:00"
        && (timers.usage-heartbeat.Timer.Persistent or null) == false
        && text timers.usage-heartbeat.Timer.AccuracySec == "1s"
        && text timers.usage-heartbeat.Timer.Unit == "usage-heartbeat.service"
        && text timers.usage-heartbeat.Install.WantedBy == "timers.target"
        && text timers.flow-outside-watcher.Install.WantedBy == "timers.target";
      msg = "the usage timer must poll every ten minutes and preserve the outside probe";
    }
    {
      ok =
        !(services ? field-operator-heartbeat)
        && !(timers ? field-operator-heartbeat)
        && codexUsage != null
        && plain (text services.usage-heartbeat.Service.ExecStart) == plain usageStart
        && text services.usage-heartbeat.Service.TimeoutStartSec == "45s"
        && text (services.usage-heartbeat.Service.Environment or [ ]) == "";
      msg = "the usage service must apply configured deadlines and address AgentStack's Flow and the Home-selected Codex";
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
        && settings.helper.env.WATCHER_HERDR_BIN == plain "${enabled.criomosHome.herdr.package}/bin/herdr"
        && !(settings.helper.env ? WATCHER_XDG_CONFIG_HOME)
        && !(settings.helper.env ? WATCHER_HERDR_SESSION)
        && hasPrefix "/nix/store/" settings.helper.path
        && lib.elem (builtins.dirOf settings.helper.path) settings.outside.pathPrepend
        && !(settings ? operatorBeat)
        && !(settings.commands ? journalctl)
        && !(settings.panes ? operatorTitle)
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
    grep -F -- 'exec /home/fixture/alternate-state/nexus/main/current/bin/flow "$@"' ${stackClient}
    test -f ${../../modules/home/profiles/min/flow-heartbeat/watcher.py}
    test -x ${../../modules/home/profiles/min/flow-heartbeat/herdr-watch}
    ${pkgs.python3}/bin/python3 -B ${./next_route.py} \
      ${../../modules/home/profiles/min/flow-heartbeat/watcher.py} \
      ${pkgs.writeText "flow-heartbeat-config.json" (builtins.toJSON settings)}
    ${codexUsage}/bin/codex-usage --json --codex ${codex} | ${pkgs.jq}/bin/jq -e '.rateLimits.fixture'
    ${pkgs.python3}/bin/python3 -B ${./usage_poll.py} \
      ${lib.getExe usageHeartbeat} ${codex} ${flowFixture} ${lib.getExe hungCodexHeartbeat} --prove-mutants
    touch "$out"
  ''
