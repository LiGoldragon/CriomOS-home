# The Communication Nexus at its place (vision:communication-nexus:0): the
# channel by which the machine reaches the living over Matrix, one Matrix
# thread per thing communicated; his reply in that thread comes back to the
# thread that asked through Flow, as a Living.
#
# Two units, the Nexus and its translator, run in one directory that is
# theirs alone, $XDG_STATE_HOME/nexus/<place>/ (0700): their sockets, what the
# Nexus keeps (communication.matrix) and what the translator is tuned to
# (programs.signal) are names in it, and neither takes an argument (the
# communication-nexus README, "The place"). A socket that is still there is
# not taken over, so each unit removes its own before a start.
#
# `say <place>/translator '<datom>'` reaches it, and `say
# <place>/translator-meta` its settings; `say` and communication-mcp are on
# PATH. communication-mcp is the MCP server a thread without a shell reaches
# the Nexus through; its one datom holds that socket and its tool's texts,
# given by whatever starts it. The settings (the credential's GoPass path, the
# living's Matrix id, the timings, the choosing) are said once and kept in its
# memory; Home sets none of them, so a setting changed while it runs is never
# undone by a restart. The programs are told once too: Home writes them, by
# their packages, in programs.datom of the place, for `say
# <place>/tuning "$(cat <place>/programs.datom)"`.
{
  config,
  inputs,
  lib,
  pkgs,
  user,
  ...
}:
let
  cfg = config.criomosHome.communicationNexus;
  places = config.criomosHome.nexusPlaces;
  sizeAtLeast = (import ../../../../lib/horizon-user.nix { inherit lib; }).sizeAtLeast user.size;
  package = inputs.communication-nexus.packages.${pkgs.stdenv.hostPlatform.system}.default;
  directory = "nexus/${cfg.place}";
  rm = "${pkgs.coreutils}/bin/rm";
  flowPlace = (builtins.fromJSON (builtins.readFile ./flow-agent-stack.json)).place;
  referenceDescriptor = "%S/nexus/${flowPlace}/direction-matrix/reference-0.9.0.json";
  referenceBackup = "${referenceDescriptor}.before-ethos-adoption";
  referenceUnit = "${cfg.unit}-reference";
  mainFlow = lib.optional (config.criomosHome.flowAgentStack.enable or false)
    "flow-nexus-${lib.removePrefix "v" flowPlace}.service";
  flowUnits = mainFlow
    ++ lib.optional (config.criomosHome.flowNexus.enable or false)
      "flow-nexus-${config.criomosHome.flowNexus.place}.service";
  matchReference = pkgs.writeShellApplication {
    name = "communication-match-reference";
    runtimeInputs = [ pkgs.jq pkgs.coreutils ];
    text = builtins.readFile ../../../../lib/communication-reference-command.sh;
  };
  # What the translator is tuned to is kept across Home generations, so the
  # store paths it names are rooted beside it.
  rootStorePaths = lib.escapeShellArgs [
    (import ../../../../lib/matrix-store-roots.nix { inherit lib pkgs; })
    "store-roots"
    "programs.signal"
  ];
  service = binary: {
    Type = "exec";
    UMask = "0077";
    StateDirectory = directory;
    StateDirectoryMode = "0700";
    WorkingDirectory = "%S/${directory}";
    ExecStart = "${package}/bin/${binary}";
    Restart = "on-failure";
    RestartSec = cfg.restartDelay;
  };
  tool = pkgs.runCommand "communication-nexus-tool" { } ''
    mkdir -p $out/bin
    ln -s ${package}/bin/say ${package}/bin/communication-mcp $out/bin/
  '';
in
{
  options.criomosHome.communicationNexus = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = config.criomosHome.flowAgentStack.enable;
      description = "Serve the Communication Nexus for this user.";
    };
    place = lib.mkOption {
      type = lib.types.strMatching "[a-z][a-z0-9-]*";
      default = "communication";
      description = "The place of the Communication Nexus, its own and shared with none.";
    };
    unit = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = "communication-nexus";
      description = "The Nexus's unit.";
    };
    translatorUnit = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = "communication-translator";
      description = "The translator's unit; the Nexus's is started after it.";
    };
    restartDelay = lib.mkOption {
      type = lib.types.str;
      default = "10s";
      description = "Delay after a failure before a unit is started again.";
    };
    package = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = package;
    };
  };

  config = lib.mkIf (sizeAtLeast "Min" && cfg.enable) {
    home.packages = [ tool ];
    # The four it is tuned to: the Matrix client, the secret reader, the
    # renderer, and Flow at main.
    xdg.stateFile."${directory}/programs.datom".text = ''
      { Some.{ ${package}/bin/communication-matrix [] }
        Some.{ ${pkgs.gopass}/bin/gopass [] }
        Some.{ ${package}/bin/communication-render [ «{ Default white 2 16 }» ] }
        Some.{ ${config.criomosHome.flowAgentStack.clientDirectory}/flow [] } }
    '';
    systemd.user.services.${referenceUnit} = {
      Unit = {
        Description = "Match the scoped Communication tool before Flow opens threads";
        After = [ places.unit ];
        Before = flowUnits ++ [ "${cfg.unit}.service" ];
        X-SwitchMethod = "keep-old";
      };
      Service = {
        Type = "oneshot";
        RemainAfterExit = true;
        UMask = "0077";
        ExecStart = "${lib.getExe matchReference} ${lib.escapeShellArgs [
          referenceDescriptor
          "${package}/bin/communication-reference-mcp"
          referenceBackup
        ]}";
      };
      Install.WantedBy = flowUnits ++ [ "${cfg.unit}.service" ];
    };
    # Both leave what serves, and its intake, alone during Home switches.
    systemd.user.services.${cfg.translatorUnit} = {
      Unit = {
        Description = "The translator of the Communication Nexus";
        X-SwitchMethod = "keep-old";
      };
      Service = service "communication-translator" // {
        ExecStartPre = [
          "${rm} -f translator translator-meta tuning"
          rootStorePaths
        ];
      };
      Install.WantedBy = [ "default.target" ];
    };
    # What he wrote while it was away is told to Flow at once, so Flow is
    # there first.
    systemd.user.services.${cfg.unit} = {
      Unit = {
        Description = "The Communication Nexus";
        X-SwitchMethod = "keep-old";
        After = [ "${cfg.translatorUnit}.service" ] ++ mainFlow;
      };
      Service = service "communication-nexus" // {
        ExecStartPre = "${rm} -f nexus nexus-meta";
      };
      Install.WantedBy = [ "default.target" ];
    };
  };
}
