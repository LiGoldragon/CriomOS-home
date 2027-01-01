{
  config,
  lib,
  pkgs,
  ...
}:
# The independent probe of the Flow Nexus runs from the Home.
let
  inherit (lib)
    concatStringsSep
    mkIf
    mkOption
    types
    ;
  cfg = config.criomosHome.flowHeartbeat;
  stack = config.criomosHome.flowAgentStack;
  home = config.home.homeDirectory;

  scriptDirectory = ./flow-heartbeat;
  watcherScript = "${scriptDirectory}/watcher.py";
  # The helper is found by name through the watcher's pathPrepend, so it sits
  # alone in a bin directory of its own.
  helperName = "herdr-watch";
  helperBin = pkgs.runCommand "flow-outside-watcher-bin" { } ''
    install -Dm755 ${scriptDirectory}/${helperName} $out/bin/${helperName}
  '';
  configFileName = "flow-outside-watcher/config.json";

  # The watcher must reach its own place even before the ordinary client cut.
  flowClient = "${place.clients}/bin/${config.criomosHome.flowCurrent.flow}";
  place = config.criomosHome.parallelFlow;
  direction = (builtins.fromJSON (builtins.readFile ./flow-agent-stack.json)).watchAddress;

  unitNames = [
    "field-operator-heartbeat.service"
    "field-operator-heartbeat.timer"
    "flow-outside-watcher.service"
    "flow-outside-watcher.timer"
  ];

  # Keep the probe and its only escalation on one declared place.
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
      probe = "MetaflowsWithIds";
      okPrefix = "ListedWithIds.";
      timeoutSeconds = 20;
    };
    panes = {
      directionTitle = direction;
    };
    messages = {
      directionPrompt = "This is the outside watcher of the Flow Nexus. Flow has not answered its directory probe. Please look at it.";
    };
    outside = {
      model = "haiku";
      maxTurns = 20;
      timeoutSeconds = 600;
      allowedTools = [
        "Bash(${helperName} agent list*)"
        "Bash(${helperName} agent read*)"
        "Bash(${helperName} agent prompt*)"
        "Bash(${flowClient} 'Read.*)"
        "Bash(${flowClient} 'MetaflowsWithIds')"
        "Read"
      ];
      prompt = ''
        You are the outside watcher's helper. You are bound to no Flow Nexus; you are not a flow and have no flow identity.

        The failure that woke you: {failure}
        What to do:
        1. Read Flow's state: run ${flowClient} 'Read.${direction}' and ${flowClient} 'MetaflowsWithIds'.
        2. Find Direction's pane by the title containing '{direction_title}': run {helper} agent list, then {helper} agent read <pane>. Never use a remembered id.
        3. If Direction needs to know the probe failed, send that pane at most one {helper} agent prompt <pane> "<text>", saying that you are the outside watcher's helper, bound to no flow.
        4. Never stop, close, kill or restart anything. Use no command but the allowed ones.
        5. End with a one-paragraph report of what you saw and did.'';
      testPrompt = "Read only. Run {helper} agent list and ${flowClient} 'Read.${direction}'. Prompt nobody. Report in exactly two lines: line one what agent list showed (pane count and statuses), line two what Flow answered.";
      testAllowedTools = [
        "Bash(${helperName} agent list*)"
        "Bash(${flowClient} 'Read.*)"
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
        WATCHER_HERDR_BIN = "${place.clients}/bin/herdr";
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

  config = mkIf stack.enable {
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
  };
}
