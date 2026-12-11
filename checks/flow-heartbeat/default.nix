{ inputs, pkgs, ... }:
# The Flow heartbeat evaluates to no unit by default, enables itself for a user
# whose capabilities hold the heartbeat capability alone, and renders the Operator beat and, when enabled on
# its own, the held outside watcher as the hand-made units they replace. The
# beat's Notice names the reader built from configuration, by its path and by
# the SHA-256 the built file has.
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
  # The capability that enables the heartbeat, as the module reads it.
  heartbeat = (lib.importJSON ../../modules/home/profiles/min/flow-heartbeat.json).capability;
  # Every fixture is on the one node; only the capabilities decide.
  nodeName = "ouranos";
  mkHome =
    {
      userName,
      capabilities,
      extraModule ? { },
    }:
    inputs.home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      extraSpecialArgs = {
        inherit inputs;
        user = {
          inherit capabilities;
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
        ../../modules/home/builder-cargo.nix
        ../../modules/home/profiles/min/codex-current.nix
        ../../modules/home/profiles/min/field-monitoring.nix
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

  withHeartbeat =
    (mkHome {
      userName = "li";
      capabilities = [ heartbeat ];
    }).config;
  withoutCapability =
    (mkHome {
      userName = "li";
      capabilities = [ ];
    }).config;
  # Another capability, the agent stack's among them, enables nothing here.
  withAgentStack =
    (mkHome {
      userName = "li";
      capabilities = [ "AgentStack" ];
    }).config;
  forced =
    (mkHome {
      userName = "li";
      capabilities = [ ];
      extraModule.criomosHome.flowHeartbeat.enable = true;
    }).config;
  # The place flow-agent-stack.nix gives the heartbeat: main's stable client.
  onMain =
    (mkHome {
      userName = "li";
      capabilities = [ heartbeat ];
      extraModule.criomosHome.flowHeartbeat.nexus = {
        configHome = "/home/li/.config";
        clientDirectory = "/home/li/.local/state/nexus/main/current/bin";
        journalIdentifier = "field-operator-heartbeat-main";
      };
    }).config;
  # Another user's reader holds none of li's values.
  forGuest =
    (mkHome {
      userName = "guest";
      capabilities = [ ];
      extraModule.criomosHome.flowHeartbeat.enable = true;
    }).config;
  watching =
    (mkHome {
      userName = "li";
      capabilities = [ heartbeat ];
      extraModule.criomosHome.flowHeartbeat.watcher.enable = true;
    }).config;

  beat = "field-operator-heartbeat";
  services = withHeartbeat.systemd.user.services;
  timers = withHeartbeat.systemd.user.timers;
  watcherServices = watching.systemd.user.services;
  watcherTimers = watching.systemd.user.timers;
  settings = builtins.fromJSON (
    plain watching.xdg.configFile."flow-outside-watcher/config.json".text
  );

  # The heartbeat Notice, with an observable ledger entry (Direction Code, mzz9),
  # naming the reader Heartbeat runs and the digest it states for it.
  reader = onMain.criomosHome.flowHeartbeat.reader;
  stated = builtins.match ".*READ=([^,]*), SHA-256 ([0-9a-f]{64}),.*" (plain onMain.criomosHome.flowHeartbeat.operatorBeat.notice);
  statedReader = if stated == null then "" else builtins.elemAt stated 0;
  statedDigest = if stated == null then "" else builtins.elemAt stated 1;
  expectedNotice = "Run one heartbeat as role:heartbeat:0 says, with READ=${plain "${reader}"}, SHA-256 ${statedDigest}, its settings read from /home/li/primary/flows/heartbeat/settings.datom and Flow's Configuration. Run that reader, never the workspace read.sh. Record delivery of this Notice and its request ID in /home/li/primary/flows/heartbeat/ledger.md. Report to direction as the role requires; this Notice asks for no answer.";
  beatExecStart = client: "\"${client}\" \"Send.{ { Operation Heartbeat } Notice.«${expectedNotice}» }\"";
  nextClient = "/home/li/.local/state/nexus/v0810/current/bin/flow";
  nextEnvironment = "\"XDG_CONFIG_HOME=/home/li/.config/nexus-v0810\"";
  nextJournalIdentifier = "field-operator-heartbeat-next";
  mainClient = "/home/li/.local/state/nexus/main/current/bin/flow";
  mainServices = onMain.systemd.user.services;

  checks = [
    {
      ok = declared withoutCapability == [ ] && declared withAgentStack == [ ];
      msg = "the Flow heartbeat is declared for a user without the heartbeat capability";
    }
    {
      ok = declared withHeartbeat == [ beat ] && declared forced == [ beat ] && declared watching == units;
      msg = "the Flow heartbeat is missing for a user with the heartbeat capability or when enabled explicitly";
    }
    {
      ok = !(withHeartbeat.xdg.configFile ? "flow-outside-watcher/config.json");
      msg = "the held outside watcher is declared without its own enable";
    }
    {
      ok = !(withoutCapability.home.activation ? flowHeartbeatHandMadeUnits);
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
        (plain (text services.field-operator-heartbeat.Service.ExecStart)) == beatExecStart nextClient
        && (text services.field-operator-heartbeat.Service.Environment) == nextEnvironment
        && (text services.field-operator-heartbeat.Service.SyslogIdentifier) == nextJournalIdentifier;
      msg = "the Operator beat does not send the Notice to Operation Heartbeat";
    }
    {
      ok =
        (plain (text mainServices.field-operator-heartbeat.Service.ExecStart)) == beatExecStart mainClient
        && (text mainServices.field-operator-heartbeat.Service.Environment) == "\"XDG_CONFIG_HOME=/home/li/.config\""
        && (text mainServices.field-operator-heartbeat.Service.SyslogIdentifier) == "field-operator-heartbeat-main";
      msg = "the Operator beat on main's place does not send the Notice through main's stable client";
    }
    {
      ok = statedReader == plain "${reader}" && hasPrefix "/nix/store/" statedReader;
      msg = "the beat's Notice does not name the reader this Home builds";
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
        withHeartbeat.home.activation ? flowHeartbeatHandMadeUnits
        && hasInfix "field-operator-heartbeat.timer" withHeartbeat.home.activation.flowHeartbeatHandMadeUnits.data
        && hasInfix "flow-outside-watcher/config.json" withHeartbeat.home.activation.flowHeartbeatHandMadeUnits.data;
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
    # The reader the Notice names is the file whose digest it states, with
    # every value filled, Home's Herdr and the Flow seat's Codex in it, and
    # another user's reader holds none of li's values.
    echo "${statedDigest}  ${reader}" | ${pkgs.coreutils}/bin/sha256sum --check --strict
    test -x ${reader}
    ${pkgs.stdenv.shellDryRun} ${reader}
    if ${pkgs.gnugrep}/bin/grep -nE '@[A-Za-z]+@' ${reader}; then exit 1; fi
    ${pkgs.gnugrep}/bin/grep -qxF 'HERDR=${onMain.criomosHome.herdr.package}/bin/herdr      # Herdr; the session and its root are Flow'"'"'s, read from its Configuration' ${reader}
    ${pkgs.gnugrep}/bin/grep -qxF 'CODEX_BIN=${onMain.criomosHome.codexAppServers.flowSeatServer.package}/bin/codex' ${reader}
    ${pkgs.gnugrep}/bin/grep -qxF 'CODEX_SOCKETS=(${onMain.criomosHome.codexAppServers.flowSeatServer.socket})' ${reader}
    ${pkgs.gnugrep}/bin/grep -qxF 'HERE=/home/li/primary/flows/heartbeat' ${reader}
    if ${pkgs.gnugrep}/bin/grep -nE '/home/li/|github\.com/li$' ${forGuest.criomosHome.flowHeartbeat.reader}; then exit 1; fi
    touch $out
  ''
