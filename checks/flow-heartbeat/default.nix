{ inputs, pkgs, ... }:
# Check the usage poll and the independent Flow probe without making a beat.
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
    "usage-heartbeat"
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
      extraModule.criomosHome.flowHeartbeat = {
        enable = true;
        nexus.clientDirectory = "/fixture/flow";
      };
    }).config;

  services = onOuranos.systemd.user.services;
  timers = onOuranos.systemd.user.timers;
  settings = builtins.fromJSON (
    plain onOuranos.xdg.configFile."flow-outside-watcher/config.json".text
  );

  mainClient = "/home/li/.local/state/nexus/main/current/bin/flow";
  codexUsage = lib.findFirst (
    package: lib.getName package == "codex-usage"
  ) null onOuranos.home.packages;
  usageHeartbeat =
    pkgs.callPackage ../../modules/home/profiles/min/flow-heartbeat/usage-heartbeat.nix
      {
        inherit codexUsage;
      };
  usageStart = lib.concatMapStringsSep " " (arg: ''"${arg}"'') [
    (lib.getExe usageHeartbeat)
    "--config"
    "/home/li/primary/flows/heartbeat/usage-heartbeat.conf"
    "--flow"
    mainClient
  ];
  flowFixture = pkgs.writeShellScript "flow-notice-fixture" ''
    printf '%s\n' "$@" > "$HEARTBEAT_NOTICE"
  '';
  codexFixture = pkgs.writeShellScript "codex-fixture" ''
    set -eu
    test "$1" = app-server
    IFS= read -r initialize
    IFS= read -r initialized
    IFS= read -r usage
    ${pkgs.jq}/bin/jq -nec --argjson initialize "$initialize" --argjson initialized "$initialized" --argjson usage "$usage" '
      select($initialize.method == "initialize" and $initialized.method == "initialized" and $usage.method == "account/rateLimits/read") |
      {jsonrpc:"2.0", id:2, result:{
        rateLimits:{fixture:true,planType:"fixture",primary:{usedPercent:27,resetsAt:10000}},
        ordinaryUsageAllowed:true}}'
  '';

  checks = [
    {
      ok = declared onOtherNode == [ ] && declared forOtherUser == [ ];
      msg = "the Flow heartbeat is declared for a host or user other than ouranos and li";
    }
    {
      ok = declared onOuranos == units && declared forced == units;
      msg = "the Flow heartbeat is missing for li on ouranos or when enabled explicitly";
    }
    {
      ok =
        hasInfix ''"--flow" "/fixture/flow/flow"'' (
          text forced.systemd.user.services.usage-heartbeat.Service.ExecStart
        )
        &&
          (builtins.fromJSON (plain forced.xdg.configFile."flow-outside-watcher/config.json".text))
          .commands.flow == "/fixture/flow/flow";
      msg = "a single Flow client directory must address both the poll and the watcher";
    }
    {
      ok = !(onOtherNode.home.activation ? flowHeartbeatHandMadeUnits);
      msg = "hand-made-unit removal present while the heartbeat is off";
    }
    {
      ok =
        (text timers.usage-heartbeat.Timer.OnCalendar) == "*-*-* *:00/10:00"
        && (text timers.flow-outside-watcher.Timer.OnCalendar) == "*-*-* *:19,39,59:00"
        && (timers.usage-heartbeat.Timer.Persistent or null) == false
        && (text timers.usage-heartbeat.Timer.AccuracySec) == "1s"
        && (text timers.usage-heartbeat.Timer.Unit) == "usage-heartbeat.service"
        && (text timers.usage-heartbeat.Install.WantedBy) == "timers.target"
        && (text timers.flow-outside-watcher.Install.WantedBy) == "timers.target";
      msg = "the usage timer must poll every ten minutes and preserve the outside probe";
    }
    {
      ok =
        !(services ? field-operator-heartbeat)
        && !(timers ? field-operator-heartbeat)
        && codexUsage != null
        && plain (text services.usage-heartbeat.Service.ExecStart) == plain usageStart
        &&
          text services.usage-heartbeat.Service.Environment == "PATH=${onOuranos.home.profileDirectory}/bin";
      msg = "the usage service must run the packaged poll with the declared data and Flow client";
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
        && settings.helper.env.WATCHER_HERDR_BIN == plain "${onOuranos.criomosHome.herdr.package}/bin/herdr"
        && !(settings.helper.env ? WATCHER_XDG_CONFIG_HOME)
        && !(settings.helper.env ? WATCHER_HERDR_SESSION)
        && hasPrefix "/nix/store/" settings.helper.path
        && lib.elem (builtins.dirOf settings.helper.path) settings.outside.pathPrepend
        && !(settings ? operatorBeat)
        && !(settings.commands ? journalctl)
        && !(settings.panes ? operatorTitle)
        && settings.commands.flow == mainClient
        && hasInfix mainClient settings.outside.prompt
        && hasInfix mainClient settings.outside.testPrompt;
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
    test -x ${../../modules/home/profiles/min/flow-heartbeat/herdr-watch}
    ${pkgs.python3}/bin/python3 -B ${./next_route.py} \
      ${../../modules/home/profiles/min/flow-heartbeat/watcher.py} \
      ${pkgs.writeText "flow-heartbeat-config.json" (builtins.toJSON settings)}
    ${codexUsage}/bin/codex-usage --json --codex ${codexFixture} | ${pkgs.jq}/bin/jq -e '.rateLimits.fixture'
    ${pkgs.python3}/bin/python3 -B ${./usage_poll.py} \
      ${lib.getExe usageHeartbeat} ${codexFixture} ${flowFixture}
    touch $out
  ''
