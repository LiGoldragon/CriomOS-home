{ config, lib, pkgs, inputs, ... }:
# Pulse — an hourly Tertiary scan of the flows. A headless Sonnet run reads
# the Herdr snapshot, Flow's metaflows, the flow logs, and the Claude and
# Codex quotas, writes a short report, and types a one-line pointer to it
# into the recipient's pane. It reaches Flow only through the flow CLI.
# Off unless enabled.
let
  cfg = config.criomosHome.pulse;
  system = pkgs.stdenv.hostPlatform.system;
  runner = pkgs.writeShellApplication {
    name = "pulse";
    runtimeInputs = [
      pkgs.babashka
      pkgs.nodejs
      pkgs.systemd
      (config.criomosHome.herdr.package or inputs.herdr.packages.${system}.herdr)
      config.criomos.corePackages.claude
    ];
    text = ''
      exec bb ${inputs.prompt-relay-source}/tools/pulse.clj "$@"
    '';
  };
in {
  options.criomosHome.pulse = {
    enable = lib.mkEnableOption "the hourly Pulse scan of flows and quotas";
    primaryRoot = lib.mkOption {
      type = lib.types.str;
      description = "The live workspace holding flows/, SKILL_VARIABLES.md and tools/.";
    };
    reportDirectory = lib.mkOption {
      type = lib.types.str;
      description = "Where each Pulse report is written.";
    };
    recipient = lib.mkOption {
      type = lib.types.str;
      example = "Psyche flow Secondary";
      description = "The metaflow address the report pointer goes to.";
    };
  };

  config = lib.mkIf cfg.enable {
    systemd.user.services.pulse = {
      Unit.Description = "Pulse: hourly Tertiary scan of flows and quotas";
      Service = {
        Type = "oneshot";
        TimeoutStartSec = "900s";
        NoNewPrivileges = true;
        # The flow CLI is the Flow deployment's own; it is taken from the
        # user profile, so the Pulse never pins a second Flow.
        Environment = [ "PATH=%h/.nix-profile/bin:/etc/profiles/per-user/%u/bin:/run/current-system/sw/bin" ];
        ExecStart = "${runner}/bin/pulse ${lib.escapeShellArgs [ cfg.primaryRoot cfg.reportDirectory cfg.recipient ]}";
      };
    };
    systemd.user.timers.pulse = {
      Unit.Description = "Run the Pulse every hour";
      Timer = { OnActiveSec = "1h"; OnUnitActiveSec = "1h"; Persistent = true; };
      Install.WantedBy = [ "timers.target" ];
    };
  };
}
