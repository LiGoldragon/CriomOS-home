{
  config,
  lib,
  pkgs,
  user,
  ...
}:
# Flow heartbeat — two timers that were made by hand and are declared here so
# they survive a reboot and a Home generation: the heartbeat (a Question that
# wakes the Field operator every thirty minutes, direction's rroj) and the
# outside watcher (a
# script, bound to no Flow Nexus, that wakes the Operator and Direction panes
# when the beat or Flow's Current probe goes unanswered). Off unless enabled;
# it enables itself by default for a user whose capabilities on this node hold
# the heartbeat capability, named in flow-heartbeat.json. The outside watcher
# is held: Flow 0.98 has no Answer query for it to read (444k), so it is
# declared only when enabled on its own, and its fate is Direction Code's.
#
# The beat names the reader Heartbeat runs (role:heartbeat:0's READ): the
# workspace reader's text with each host value filled from this Home's
# configuration, written to the store, and named in the Notice by its path
# and its SHA-256.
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
  data = lib.importJSON ./flow-heartbeat.json;
  home = config.home.homeDirectory;

  scriptDirectory = ./flow-heartbeat;
  watcherScript = "${scriptDirectory}/watcher.py";
  # The helper is found by name through the watcher's pathPrepend, so it sits
  # alone in a bin directory of its own.
  helperBin = pkgs.runCommand "flow-outside-watcher-bin" { } ''
    install -Dm755 ${scriptDirectory}/herdr-v0670 $out/bin/herdr-v0670
  '';
  configFileName = "flow-outside-watcher/config.json";

  # Each @name@ of the reader's text and the configuration that fills it.
  # Flow's Herdr session and its root are not here: the reader takes them from
  # Flow's own Configuration.
  codexSeat = config.criomosHome.codexAppServers.flowSeatServer;
  readerValues = {
    workspace = config.criomosHome.fieldMonitoring.primaryRoot;
    directory = cfg.directory;
    ledger = ledger;
    code = "${home}/${config.criomosHome.builderCargo.tree}";
    gitFallback = "${config.programs.git.settings.ghq.root}/github.com/${user.githubId}";
    codexSessions = "${home}/.codex*/sessions";
    claudeProjects = "${home}/.claude/projects";
    codexBin = "${codexSeat.package}/bin/codex";
    codexSocket = codexSeat.socket;
    herdr = "${config.criomosHome.herdr.package}/bin/herdr";
  };
  readerText =
    lib.replaceStrings (map (name: "@${name}@") (lib.attrNames readerValues)) (lib.attrValues readerValues)
      (builtins.readFile (scriptDirectory + "/read.sh"));
  reader = pkgs.writeTextFile {
    name = "flow-heartbeat-read";
    text = readerText;
    executable = true;
    checkPhase = ''${pkgs.stdenv.shellDryRun} "$target"'';
  };
  ledger = "${cfg.directory}/ledger.md";

  # The text of one systemd command-line word: quoted, with the characters
  # systemd reads inside quotes (backslash, quote, specifier, variable) escaped.
  systemdWord =
    text: "\"" + lib.replaceStrings [ "\\" "\"" "%" "$" ] [ "\\\\" "\\\"" "%%" "$$" ] text + "\"";

  flowClient = "${cfg.nexus.clientDirectory}/flow";
  flowMetaClient = "${cfg.nexus.clientDirectory}/flow-meta";
  flowEnvironment = systemdWord "XDG_CONFIG_HOME=${cfg.nexus.configHome}";

  beatRequest = "Send.{ { ${cfg.operatorBeat.address} } Notice.«${cfg.operatorBeat.notice}» }";

  unitNames = [
    "field-operator-heartbeat.service"
    "field-operator-heartbeat.timer"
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
      claude = "${home}/.nix-profile/bin/claude";
      journalctl = [
        "/run/current-system/sw/bin/journalctl"
        "--user"
        "-u"
        "{operatorUnit}"
        "-o"
        "short-iso"
        "--no-pager"
        "--since"
        "{journalSince}"
      ];
      commandTimeoutSeconds = 20;
    };
    flow = {
      probe = "Current.{ Direction System }";
      # Legacy outside watcher only. Its Answer query is unavailable on 0.98;
      # keep the watcher held until its replacement is qualified.
      answerPrefix = "Answer.";
      answeredPrefix = "Answered.";
      openReply = "AnswerRejected.Open";
      okPrefix = "Current.";
      timeoutSeconds = 20;
    };
    operatorBeat = {
      unit = "field-operator-heartbeat.service";
      journalSince = "-2h";
      linePattern = "^(\\S+) \\S+ ${lib.escapeRegex cfg.nexus.journalIdentifier}\\[\\d+\\]: SendAccepted\\.\\{ (\\w+) \\d+ Queued \\}";
      graceMinutes = 9;
    };
    panes = {
      operatorTitle = "{ Operation Heartbeat }";
      directionTitle = "{ Direction System }";
    };
    messages = {
      operatorPrompt = "This is the outside watcher of the Flow Nexus. Your Operator beat {beat_id}, sent at {beat_time}, is still unanswered. Please answer it, or say plainly what blocks you.";
      directionPrompt = "This is the outside watcher of the Flow Nexus. Flow has not answered its Current probe. Please look at it.";
    };
    outside = {
      model = "haiku";
      maxTurns = 20;
      timeoutSeconds = 600;
      allowedTools = [
        "Bash(herdr-v0670 agent list*)"
        "Bash(herdr-v0670 agent read*)"
        "Bash(herdr-v0670 agent prompt*)"
        "Bash(${flowClient} 'Current.*)"
        "Bash(${flowClient} 'Queues')"
        "Bash(${flowClient} 'Answer.*)"
        "Bash(${flowMetaClient} 'Inspect.*)"
        "Bash(${flowMetaClient} 'DebugDelivery.*)"
        "Read"
      ];
      prompt = ''
        You are the outside watcher's helper. You are bound to no Flow Nexus; you are not a flow and have no flow identity.

        The failure that woke you: {failure}
        Operator beat id (if any): {beat_id}; sent at {beat_time}.

        What to do:
        1. Read Flow's state: run ${flowClient} 'Current.{ Direction System }' and ${flowClient} 'Queues'.
        2. Read the panes: run {helper} agent list, then {helper} agent read <pane> for the pane whose title contains '{operator_title}' and for the pane whose title contains '{direction_title}'. Find panes by title, never by remembered id.
        3. Decide which of the two panes needs to be brought back to work. For each such pane send at most one {helper} agent prompt <pane> "<text>", plainly saying that you are the outside watcher's helper, bound to no flow, and what is waiting (for example the unanswered Operator beat).
        4. Never stop, close, kill or restart anything. Use no command but the allowed ones.
        5. End with a one-paragraph report of what you saw and did.'';
      testPrompt = "Read only. Run {helper} agent list and ${flowClient} 'Current.{ Direction System }'. Prompt nobody. Report in exactly two lines: line one what agent list showed (pane count and statuses), line two what Current answered.";
      testAllowedTools = [
        "Bash(herdr-v0670 agent list*)"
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
        "${home}/.nix-profile/bin"
        "/run/current-system/sw/bin"
      ];
    };
    helper = {
      path = "${helperBin}/bin/herdr-v0670";
      env = {
        WATCHER_HERDR_SESSION = "v0670";
        WATCHER_XDG_CONFIG_HOME = "${config.xdg.configHome}/herdr-v0670";
        # Home's plain Herdr, never the ~/.local/bin/herdr link the cutover removes.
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
    enable = mkEnableOption "the Operator beat timer and the outside watcher timer of the Flow Nexus";

    directory = mkOption {
      type = types.str;
      default = "${config.criomosHome.fieldMonitoring.primaryRoot}/flows/heartbeat";
      defaultText = lib.literalExpression ''"''${config.criomosHome.fieldMonitoring.primaryRoot}/flows/heartbeat"'';
      description = "The heartbeat's directory in the workspace: its ledger, and the settings.datom and codex-loaded.py its reader reads.";
    };

    reader = mkOption {
      type = types.package;
      readOnly = true;
      default = reader;
      defaultText = lib.literalMD "the workspace reader's text, its host values filled from this Home's configuration";
      description = "The reader the beat's Notice names: the executable Heartbeat runs as READ.";
    };

    nexus = {
      clientDirectory = mkOption {
        type = types.str;
        default = "${home}/.local/state/nexus/v0810/current/bin";
        description = "Stable bin directory maintained by the Flow place this heartbeat monitors.";
      };
      configHome = mkOption {
        type = types.str;
        default = "${config.xdg.configHome}/nexus-v0810";
        description = "XDG configuration home of the monitored Flow place.";
      };
      journalIdentifier = mkOption {
        type = types.str;
        default = "field-operator-heartbeat-next";
        description = "Journal identity for this place's heartbeat admissions (not the previous Nexus's).";
      };
    };

    operatorBeat = {
      onCalendar = mkOption {
        type = types.str;
        default = "*-*-* *:09,39:00";
        description = "When the heartbeat Notice is sent.";
      };
      address = mkOption {
        type = types.str;
        default = "Operation Heartbeat";
        description = "Faculty that receives the beat: Role and Domain.";
      };
      notice = mkOption {
        type = types.str;
        default = "Run one heartbeat as role:heartbeat:0 says, with READ=${reader}, SHA-256 ${builtins.hashString "sha256" readerText}, its settings read from ${cfg.directory}/settings.datom and Flow's Configuration. Run that reader, never the workspace read.sh. Record delivery of this Notice and its request ID in ${ledger}. Report to direction as the role requires; this Notice asks for no answer.";
        defaultText = lib.literalExpression ''"Run one heartbeat as role:heartbeat:0 says, with READ=''${config.criomosHome.flowHeartbeat.reader}, SHA-256 ..., ..."'';
        description = "Text of the Notice the beat sends.";
      };
    };

    watcher = {
      enable = mkEnableOption "the outside watcher, held since Flow 0.98 removed the Answer query it reads";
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
      criomosHome.flowHeartbeat.enable = mkDefault (builtins.elem data.capability user.capabilities);
    }
    (mkIf cfg.enable {
      systemd.user.services.field-operator-heartbeat = {
        Unit.Description = "Send the heartbeat Notice to Operation Heartbeat";
        Service = {
          Type = "oneshot";
          Environment = [ flowEnvironment ];
          ExecStart = "${systemdWord flowClient} ${systemdWord beatRequest}";
          # A cutover must not interpret an earlier Nexus's request id on Next.
          SyslogIdentifier = cfg.nexus.journalIdentifier;
          Restart = "no";
        };
      };
      systemd.user.timers.field-operator-heartbeat = {
        Unit.Description = "Wake the Field operator for one heartbeat every thirty minutes";
        Timer = {
          OnCalendar = cfg.operatorBeat.onCalendar;
          AccuracySec = "1s";
          Persistent = false;
          Unit = "field-operator-heartbeat.service";
        };
        Install.WantedBy = [ "timers.target" ];
      };
    })
    (mkIf (cfg.enable && cfg.watcher.enable) {
      systemd.user.services.flow-outside-watcher = {
        Unit.Description = "Outside watcher of the Flow Nexus";
        Service = {
          Type = "oneshot";
          Environment = [ flowEnvironment ];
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
    })
    (mkIf cfg.enable {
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
