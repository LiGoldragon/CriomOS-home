# The Energy Nexus and its translator: two units in one place, the directory
# where each program finds everything by its name (the energy-nexus README).
# Neither takes an argument. The two first files, the settings and the programs
# the translator calls, are declared here; `energy-compile`, run once in the
# place, makes from them what the two programs read. A person speaks to it with
# `say <socket> <datom>`.
{
  config,
  inputs,
  lib,
  pkgs,
  user,
  ...
}:
let
  cfg = config.criomosHome.energyNexus;
  sizeAtLeast = (import ../../../../lib/horizon-user.nix { inherit lib; }).sizeAtLeast user.size;
  package = inputs.energy.packages.${pkgs.stdenv.hostPlatform.system}.default;
  # Where another program brings the same `say` with it, that one is taken.
  say = lib.lowPrio (pkgs.callPackage ../../../../packages/say { });
  tools = pkgs.runCommand "energy-nexus-tools" { } ''
    mkdir -p $out/bin
    ln -s ${package}/bin/energy-pace ${package}/bin/energy-compile $out/bin/
  '';
  service = binary: sockets: {
    Type = "exec";
    UMask = "0077";
    StateDirectory = "nexus/${cfg.place}";
    StateDirectoryMode = "0700";
    WorkingDirectory = "%S/nexus/${cfg.place}";
    ExecStartPre = "${pkgs.coreutils}/bin/rm -f ${sockets}";
    ExecStart = "${package}/bin/${binary}";
    Restart = "on-failure";
    RestartSec = "2s";
  };
in
{
  options.criomosHome.energyNexus = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = config.criomosHome.flowAgentStack.enable;
    };
    place = lib.mkOption {
      type = lib.types.str;
      default = "energy";
      description = "The name of its directory in $XDG_STATE_HOME/nexus.";
    };
    unit = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = "energy-nexus";
      description = "The unit of the Nexus.";
    };
    translatorUnit = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = "energy-translator";
      description = "The unit of the translator.";
    };
    package = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = package;
    };
  };

  config = lib.mkIf (sizeAtLeast "Min" && cfg.enable) {
    home.packages = [
      say
      tools
    ];
    xdg.stateFile."nexus/${cfg.place}/matrix.datom".source = ./energy-matrix.datom;
    # Codex, where Claude is asked and its credentials, Flow's socket, and how
    # long a call waits.
    xdg.stateFile."nexus/${cfg.place}/programs.datom".text = ''
      { { ${config.home.profileDirectory}/bin/codex [ app-server ] }
        { https://api.anthropic.com/api/oauth/usage ${config.home.homeDirectory}/.claude/.credentials.json }
        ${config.xdg.stateHome}/nexus/next/flow/nexus
        30000 }
    '';
    systemd.user.services.${cfg.translatorUnit} = {
      Unit.Description = "The translator of the Energy Nexus";
      Service = service "energy-translator" "translator translator-meta tuning";
      Install.WantedBy = [ "default.target" ];
    };
    systemd.user.services.${cfg.unit} = {
      Unit = {
        Description = "The Energy Nexus";
        After = [ "${cfg.translatorUnit}.service" ];
      };
      Service = service "energy-nexus-daemon" "nexus nexus-meta";
      Install.WantedBy = [ "default.target" ];
    };
  };
}
