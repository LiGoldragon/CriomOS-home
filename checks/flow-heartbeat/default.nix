{ inputs, pkgs, ... }:
# The Flow heartbeat evaluates to no unit by default, enables itself for the
# user li on ouranos alone, and renders the Operator beat and, when enabled on
# its own, the held outside watcher as the hand-made units they replace.
let
  inherit (pkgs) lib;
  # Regex-based string predicates refuse store-path context; compare text only.
  plain = builtins.unsafeDiscardStringContext;
  hasInfix = infix: text: lib.hasInfix (plain infix) (plain text);
  hasPrefix = prefix: text: lib.hasPrefix (plain prefix) (plain text);
  # Home Manager stores unit values as lists; read single values as text.
  text =
    value:
    if builtins.isList value then lib.concatStringsSep " " (map toString value) else toString value;
  mkHome =
    {
      nodeName,
      userName,
      extraModule ? { },
    }:
    inputs.home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      extraSpecialArgs = {
        inherit inputs;
        user = {
          capabilities = [ ];
          size = "Min";
          useColemak = false;
          hasPublicKey = false;
          gitSigningKey = "";
          matrixId = "";
          isMultimediaDev = false;
          emailAddress = "${userName}@example.invalid";
          githubId = userName;
          name = userName;
          publicKeys = [ ];
        };
        horizon.node = {
          name = nodeName;
          machine.architecture = "x86_64";
        };
        hexis = inputs.hexis.packages.${pkgs.stdenv.hostPlatform.system}.default;
        rustToolchain = pkgs.rustc;
      };
      modules = [
        ../../modules/home/core-packages.nix
        ../../modules/home/profiles/min/codex-next.nix
        ../../modules/home/profiles/min/default.nix
        ../../modules/home/profiles/min/flow-heartbeat.nix
        {
          home = {
            username = userName;
            homeDirectory = "/home/${userName}";
            stateVersion = "26.11";
          };
        }
        extraModule
      ];
    };

  units = [
    "field-operator-heartbeat"
    "flow-outside-watcher"
  ];
  declared =
    config:
    lib.filter (
      name: config.systemd.user.services ? ${name} || config.systemd.user.timers ? ${name}
    ) units;

  onOuranos =
    (mkHome {
      nodeName = "ouranos";
      userName = "li";
    }).config;
  onOtherNode =
    (mkHome {
      nodeName = "tiamat";
      userName = "li";
    }).config;
  forOtherUser =
    (mkHome {
      nodeName = "ouranos";
      userName = "guest";
    }).config;
  forced =
    (mkHome {
      nodeName = "tiamat";
      userName = "li";
      extraModule.criomosHome.flowHeartbeat.enable = true;
    }).config;
  watching =
    (mkHome {
      nodeName = "ouranos";
      userName = "li";
      extraModule.criomosHome.flowHeartbeat.watcher.enable = true;
    }).config;

  beat = "field-operator-heartbeat";
  services = onOuranos.systemd.user.services;
  timers = onOuranos.systemd.user.timers;
  watcherServices = watching.systemd.user.services;
  watcherTimers = watching.systemd.user.timers;
  settings = builtins.fromJSON (
    plain watching.xdg.configFile."flow-outside-watcher/config.json".text
  );

  # The heartbeat Notice, with an observable ledger entry (Direction Code, mzz9).
  expectedNotice = "Run one heartbeat as role:heartbeat:0 says. Record delivery of this Notice and its request ID in /home/li/primary/flows/heartbeat/ledger.md. Report to direction as the role requires; this Notice asks for no answer.";
  nextClient = "/home/li/.local/state/nexus/v0810/current/bin/flow";
  nextEnvironment = "\"XDG_CONFIG_HOME=/home/li/.config/nexus-v0810\"";
  nextJournalIdentifier = "field-operator-heartbeat-next";
  expectedBeatExecStart = "\"${nextClient}\" \"Send.{ { Operation Heartbeat } Notice.«${expectedNotice}» }\"";

  checks = [
    {
      ok = declared onOtherNode == [ ] && declared forOtherUser == [ ];
      msg = "the Flow heartbeat is declared for a host or user other than ouranos and li";
    }
    {
      ok = declared onOuranos == [ beat ] && declared forced == [ beat ] && declared watching == units;
      msg = "the Flow heartbeat is missing for li on ouranos or when enabled explicitly";
    }
    {
      ok = !(onOuranos.xdg.configFile ? "flow-outside-watcher/config.json");
      msg = "the held outside watcher is declared without its own enable";
    }
    {
      ok = !(onOtherNode.home.activation ? flowHeartbeatHandMadeUnits);
      msg = "hand-made-unit removal present while the heartbeat is off";
    }
    {
      ok =
        (text timers.field-operator-heartbeat.Timer.OnCalendar) == "*-*-* *:09,39:00"
        && (text watcherTimers.flow-outside-watcher.Timer.OnCalendar) == "*-*-* *:19,39,59:00"
        && (text timers.field-operator-heartbeat.Timer.Persistent) == ""
        && (text timers.field-operator-heartbeat.Timer.AccuracySec) == "1s"
        && (text timers.field-operator-heartbeat.Install.WantedBy) == "timers.target"
        && (text watcherTimers.flow-outside-watcher.Install.WantedBy) == "timers.target";
      msg = "a heartbeat timer differs from the hand-made one";
    }
    {
      ok =
        (plain (text services.field-operator-heartbeat.Service.ExecStart)) == expectedBeatExecStart
        && (text services.field-operator-heartbeat.Service.Environment) == nextEnvironment
        && (text services.field-operator-heartbeat.Service.SyslogIdentifier) == nextJournalIdentifier;
      msg = "the Operator beat does not send the Notice to Operation Heartbeat";
    }
    {
      ok =
        hasPrefix "${pkgs.python3}/bin/python3 -I " (text watcherServices.flow-outside-watcher.Service.ExecStart)
        && hasInfix "/watcher.py --config %h/.config/flow-outside-watcher/config.json run" (
          text watcherServices.flow-outside-watcher.Service.ExecStart
        )
        && (text watcherServices.flow-outside-watcher.Service.Environment) == nextEnvironment;
      msg = "the outside watcher does not run with the Flow Next environment";
    }
    {
      ok =
        settings.systemd.onCalendar == "*-*-* *:19,39,59:00"
        && settings.helper.env.WATCHER_HERDR_BIN == plain "${watching.criomosHome.herdr.package}/bin/herdr"
        && hasPrefix "/nix/store/" settings.helper.path
        && lib.elem (builtins.dirOf settings.helper.path) settings.outside.pathPrepend
        && settings.operatorBeat.unit == "field-operator-heartbeat.service"
        && settings.commands.flow == nextClient
        && hasInfix nextJournalIdentifier settings.operatorBeat.linePattern
        && hasInfix nextClient settings.outside.prompt
        && settings.flow.probe == "Current.{ Direction System }"
        && settings.panes.operatorTitle == "{ Operation Heartbeat }"
        && settings.panes.directionTitle == "{ Direction System }"
        && hasInfix nextClient settings.outside.testPrompt;
      msg = "the outside watcher configuration differs from the hand-made one";
    }
    {
      ok =
        onOuranos.home.activation ? flowHeartbeatHandMadeUnits
        && hasInfix "field-operator-heartbeat.timer" onOuranos.home.activation.flowHeartbeatHandMadeUnits.data
        && hasInfix "flow-outside-watcher/config.json" onOuranos.home.activation.flowHeartbeatHandMadeUnits.data;
      msg = "hand-made-unit removal missing while the heartbeat is on";
    }
  ];
  failures = lib.filter (check: !check.ok) checks;
in
if failures != [ ] then
  throw (lib.concatMapStringsSep "\n" (check: check.msg) failures)
else
  pkgs.runCommand "flow-heartbeat" { } ''
    set -eu
    # The outside watcher and its helper are the ones the units run.
    test -f ${../../modules/home/profiles/min/flow-heartbeat/watcher.py}
    test -x ${../../modules/home/profiles/min/flow-heartbeat/herdr-v0670}
    ${pkgs.python3}/bin/python3 -B ${./next_route.py} \
      ${../../modules/home/profiles/min/flow-heartbeat/watcher.py} \
      ${pkgs.writeText "flow-heartbeat-config.json" (builtins.toJSON settings)}
    touch $out
  ''
