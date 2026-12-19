{
  config,
  horizon,
  inputs,
  lib,
  pkgs,
  user,
  ...
}:
# The usage poll and the independent probe of the Flow Nexus each run from
# the Home. The usage script owns its own schedule for publishing beats.
let
  inherit (lib)
    concatStringsSep
    mkDefault
    mkEnableOption
    mkIf
    mkMerge
    mkOption
    types
    ;
  cfg = config.criomosHome.flowHeartbeat;
  home = config.home.homeDirectory;
  flowRoute = builtins.fromJSON (builtins.readFile ./flow-agent-stack.json);

  scriptDirectory = ./flow-heartbeat;
  watcherScript = "${scriptDirectory}/watcher.py";
  # The helper is found by name through the watcher's pathPrepend, so it sits
  # alone in a bin directory of its own.
  helperName = "herdr-watch";
  helperBin = pkgs.runCommand "flow-outside-watcher-bin" { } ''
    install -Dm755 ${scriptDirectory}/${helperName} $out/bin/${helperName}
  '';
  configFileName = "flow-outside-watcher/config.json";

  # The text of one systemd command-line word: quoted, with the characters
  # systemd reads inside quotes (backslash, quote, specifier, variable) escaped.
  systemdWord =
    text: "\"" + lib.replaceStrings [ "\\" "\"" "%" "$" ] [ "\\\\" "\\\"" "%%" "$$" ] text + "\"";

  flowClient = "${cfg.nexus.clientDirectory}/${flowRoute.clients.ordinary}";
  flowMetaClient = "${cfg.nexus.clientDirectory}/${flowRoute.clients.meta}";
  codexUsage = pkgs.writeShellScriptBin "codex-usage" ''
    exec ${lib.getExe pkgs.babashka} ${inputs.makeshift-tools}/codex-usage "$@"
  '';
  usageHeartbeat = pkgs.callPackage (scriptDirectory + "/usage-heartbeat.nix") {
    inherit codexUsage;
  };

  unitNames = [
    "field-operator-heartbeat.service"
    "field-operator-heartbeat.timer"
    "usage-heartbeat.service"
    "usage-heartbeat.timer"
    "flow-outside-watcher.service"
    "flow-outside-watcher.timer"
  ];

  # The settings the outside watcher read from its hand-made config.json.
  defaultSettings = {
    paths = {
      state = "${home}/.local/state/flow-outside-watcher/state.json";
      runLog = "${home}/.local/state/flow-outside-watcher/run.log";
      outsideLogDir = "${home}/.local/state/flow-outside-watcher";
      outsideLogPattern = "outside-{timestamp}.log";
      testOutsideLogPattern = "outside-test-{timestamp}.log";
      outsideCwd = "${home}/.local/state/flow-outside-watcher/work";
    };
    commands = {
      flow = flowClient;
      claude = "${config.home.profileDirectory}/bin/claude";
      commandTimeoutSeconds = 20;
    };
    flow = {
      probe = "Current.{ Psyche direction Opus }";
      okPrefix = "Current.";
      timeoutSeconds = 20;
    };
    panes = {
      directionTitle = "{ Psyche direction Opus";
    };
    messages = {
      directionPrompt = "This is the outside watcher of the Flow Nexus. Flow has not answered its Current probe. Please look at it.";
    };
    outside = {
      model = "haiku";
      maxTurns = 20;
      timeoutSeconds = 600;
      allowedTools = [
        "Bash(${helperName} agent list*)"
        "Bash(${helperName} agent read*)"
        "Bash(${helperName} agent prompt*)"
        "Bash(${flowClient} 'Current.*)"
        "Bash(${flowClient} 'Queues')"
        "Bash(${flowMetaClient} 'Inspect.*)"
        "Bash(${flowMetaClient} 'DebugDelivery.*)"
        "Read"
      ];
      prompt = ''
        You are the outside watcher's helper. You are bound to no Flow Nexus; you are not a flow and have no flow identity.

        The failure that woke you: {failure}
        What to do:
        1. Read Flow's state: run ${flowClient} 'Current.{ Psyche direction Opus }' and ${flowClient} 'Queues'.
        2. Find Direction's pane by the title containing '{direction_title}': run {helper} agent list, then {helper} agent read <pane>. Never use a remembered id.
        3. If Direction needs to know the probe failed, send that pane at most one {helper} agent prompt <pane> "<text>", saying that you are the outside watcher's helper, bound to no flow.
        4. Never stop, close, kill or restart anything. Use no command but the allowed ones.
        5. End with a one-paragraph report of what you saw and did.'';
      testPrompt = "Read only. Run {helper} agent list and ${flowClient} 'Current.{ Psyche direction Opus }'. Prompt nobody. Report in exactly two lines: line one what agent list showed (pane count and statuses), line two what Current answered.";
      testAllowedTools = [
        "Bash(${helperName} agent list*)"
        "Bash(${flowClient} 'Current.*)"
      ];
      testMaxTurns = 8;
      removeEnvPrefixes = [
        "FLOW_"
        "HERDR_"
        "CLAUDE_CODE_"
        "CLAUDECODE"
        "CLAUDE_PID"
        "CLAUDE_EFFORT"
        "CODEX_"
      ];
      keepEnv = [ "CLAUDE_CODE_OAUTH_TOKEN" ];
      pathPrepend = [
        "${helperBin}/bin"
        "${home}/.local/bin"
        "${config.home.profileDirectory}/bin"
        "/run/current-system/sw/bin"
      ];
    };
    helper = {
      path = "${helperBin}/bin/${helperName}";
      env = {
        WATCHER_HERDR_BIN = "${config.criomosHome.herdr.package}/bin/herdr";
      };
    };
    # Read by `watcher.py install` only; the units below are declared by Home.
    systemd = {
      unitDir = "${config.xdg.configHome}/systemd/user";
      serviceName = "flow-outside-watcher.service";
      timerName = "flow-outside-watcher.timer";
      python = "${pkgs.python3}/bin/python3";
      script = watcherScript;
      description = "Outside watcher of the Flow Nexus";
      onCalendar = cfg.watcher.onCalendar;
      accuracySec = "1s";
      persistent = false;
    };
  };
in
{
  options.criomosHome.flowHeartbeat = {
    enable = mkEnableOption "the usage heartbeat and the outside watcher of the Flow Nexus";

    nexus = {
      clientDirectory = mkOption {
        type = types.str;
        default = "${config.xdg.stateHome}/nexus/${flowRoute.place}/current/bin";
        description = "Stable client directory shared by the Flow probe and usage Notice.";
      };
    };

    usage = {
      pollCalendar = mkOption {
        type = types.str;
        default = "*-*-* *:00/10:00";
        description = "When to poll the usage script; the script decides whether a beat is due.";
      };
      configurationFile = mkOption {
        type = types.str;
        default = "${home}/primary/flows/heartbeat/usage-heartbeat.conf";
        description = "Live data read by the packaged usage heartbeat.";
      };
    };

    watcher = {
      onCalendar = mkOption {
        type = types.str;
        default = "*-*-* *:19,39,59:00";
        description = "When the outside watcher runs.";
      };
      settings = mkOption {
        type = types.attrsOf types.anything;
        default = defaultSettings;
        defaultText = lib.literalExpression "the hand-made config.json, its paths pointing into the Nix store";
        description = "Content of the outside watcher's config.json.";
      };
    };
  };

  config = mkMerge [
    {
      criomosHome.flowHeartbeat.enable = mkDefault (horizon.node.name == "ouranos" && user.name == "li");
    }
    (mkIf cfg.enable {
      home.packages = [ codexUsage ];
      systemd.user.services.usage-heartbeat = {
        Unit.Description = "Poll the subscription usage heartbeat";
        Service = {
          Type = "oneshot";
          # The executable and its tools are in the closure; a missing data
          # file is a visible service failure, not a silently skipped poll.
          ExecStart = lib.concatMapStringsSep " " systemdWord [
            (lib.getExe usageHeartbeat)
            "--config"
            cfg.usage.configurationFile
            "--flow"
            flowClient
          ];
          # codex-usage locates the Codex CLI selected by this Home.
          Environment = "PATH=${config.home.profileDirectory}/bin";
        };
      };
      systemd.user.timers.usage-heartbeat = {
        Unit.Description = "Poll for a usage heartbeat";
        Timer = {
          OnCalendar = cfg.usage.pollCalendar;
          AccuracySec = "1s";
          Persistent = false;
          Unit = "usage-heartbeat.service";
        };
        Install.WantedBy = [ "timers.target" ];
      };

      systemd.user.services.flow-outside-watcher = {
        Unit.Description = "Outside watcher of the Flow Nexus";
        Service = {
          Type = "oneshot";
          ExecStart = "${pkgs.python3}/bin/python3 -I ${watcherScript} --config %h/.config/${configFileName} run";
        };
      };
      systemd.user.timers.flow-outside-watcher = {
        Unit.Description = "Outside watcher of the Flow Nexus timer";
        Timer = {
          OnCalendar = cfg.watcher.onCalendar;
          AccuracySec = "1s";
          Persistent = false;
          Unit = "flow-outside-watcher.service";
        };
        Install.WantedBy = [ "timers.target" ];
      };

      xdg.configFile.${configFileName}.text = builtins.toJSON cfg.watcher.settings;

      # The hand-made files these units replace would make Home Manager's link
      # check refuse the generation. Remove them before that check, only where
      # they are what was made by hand: regular files, and links that do not
      # lead into a Home Manager generation.
      home.activation.flowHeartbeatHandMadeUnits = lib.hm.dag.entryBefore [ "checkLinkTargets" ] ''
        flow_heartbeat_hand_made() {
          path="$1"
          if [ -L "$path" ]; then
            case "$(readlink "$path")" in
              /nix/store/*-home-manager-files/*) return 1 ;;
            esac
            return 0
          fi
          [ -f "$path" ]
        }
        for entry in ${concatStringsSep " " unitNames}; do
          for path in "${config.xdg.configHome}/systemd/user/$entry" "${config.xdg.configHome}/systemd/user/timers.target.wants/$entry"; do
            if flow_heartbeat_hand_made "$path"; then
              verboseEcho "flow-heartbeat: removing hand-made $path"
              run rm -f "$path"
            fi
          done
        done
        if flow_heartbeat_hand_made "${config.xdg.configHome}/${configFileName}"; then
          verboseEcho "flow-heartbeat: removing hand-made ${config.xdg.configHome}/${configFileName}"
          run rm -f "${config.xdg.configHome}/${configFileName}"
        fi
      '';
    })
  ];
}
