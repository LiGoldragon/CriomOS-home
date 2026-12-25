# The Flow Nexus through the translator, at its place, beside the one that
# serves main (flow-agent-stack.nix) and sharing nothing with it: its sockets
# are $XDG_RUNTIME_DIR/nexus/<place>/flow*.sock, its memory
# $XDG_STATE_HOME/nexus/<place>/flow.memory, and its clients flow-<place> and
# flow-meta-<place>, which read their place in ~/.config/nexus/flow.datom.
#
# Two units. The pair launcher runs the Nexus and its translator. Its threads
# run in a herdr server of the place's own, `herdr --session <place>`, so they
# outlive the pair. After a restart of that server a pane is an empty shell:
# herdr's own way of resuming an agent would leave out what Flow started it
# with, and Flow starts the thread's next flow instead.
#
# Its settings (flow-meta's Configure: herdr's socket, Curriculum's, the
# harnesses, the models) are state in its memory; Home sets none of them.
{
  config,
  inputs,
  lib,
  pkgs,
  user,
  ...
}:
let
  cfg = config.criomosHome.flowNexus;
  places = config.criomosHome.nexusPlaces;
  sizeAtLeast = (import ../../../../lib/horizon-user.nix { inherit lib; }).sizeAtLeast user.size;
  package = inputs.flow-nexus.packages.${pkgs.stdenv.hostPlatform.system}.default;
  herdr = config.criomosHome.herdr.package;
  curriculum = "${config.criomosHome.curriculumInstances.main.unit}.service";
  runtime = "%t/nexus/${cfg.place}";
  state = "%S/nexus/${cfg.place}";

  start = pkgs.writeShellScript "flow-nexus-start-pair" ''
    set -eu
    ${import ../../../../lib/datom-string-shell.nix}
    runtime=$1
    state=$2
    shift 2
    exec ${package}/bin/flow-pair "{ ${cfg.place} $(datom_string "$runtime") $(datom_string "$state") }" "$@"
  '';

  # Its own directories: the flows' links and system prompts, with the
  # programs a flow runs, those of the pair that serves it; and the CODEX_HOME
  # of its Codex threads, with the user's sign-in and the trust that lets them
  # start in the workspace.
  directories = pkgs.writeText "flow-nexus-${cfg.place}.conf" ''
    d ${runtime}/flow 0700
    L+ ${runtime}/flow/bin - - - - ${package}/bin
    d ${state}/flow 0700
    d ${state}/flow/codex 0700
    L ${state}/flow/codex/auth.json - - - - %h/.codex/auth.json
    f ${state}/flow/codex/config.toml 0600 - - - [projects."%h/primary"]\ntrust_level = "trusted"\n
  '';

  # The user's herdr configuration, but for the resuming.
  herdrConfiguration = pkgs.runCommand "herdr-${cfg.place}.toml" { } ''
    cat ${config.xdg.configFile."herdr/config.toml".source} > $out
    printf '\n[session]\nresume_agents_on_restore = false\n' >> $out
  '';
in
{
  options.criomosHome.flowNexus = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = config.criomosHome.flowAgentStack.enable;
      description = "Serve the Flow Nexus through the translator for this user.";
    };
    place = lib.mkOption {
      type = lib.types.strMatching "[a-z][a-z0-9-]*";
      default = "next";
      description = "The place it runs at; one of criomosHome.nexusPlaces.places.";
    };
  };

  config = lib.mkIf (sizeAtLeast "Min" && cfg.enable) {
    assertions = [
      {
        assertion = builtins.elem cfg.place places.places;
        message = "criomosHome.flowNexus.place ${cfg.place} is not one of criomosHome.nexusPlaces.places.";
      }
    ];
    xdg.configFile."nexus/flow.datom".text = ''
      { ${cfg.place} }
    '';
    home.file.".local/bin/flow-${cfg.place}".source = "${package}/bin/flow";
    home.file.".local/bin/flow-meta-${cfg.place}".source = "${package}/bin/flow-meta";

    systemd.user.services."flow-nexus-${cfg.place}" = {
      Unit = {
        Description = "Flow Nexus at ${cfg.place}";
        X-SwitchMethod = "keep-old";
        Wants = [ curriculum ];
        After = [
          places.unit
          curriculum
        ];
      };
      Service = {
        Type = "exec";
        UMask = "0077";
        # The launcher ends the Nexus and the translator in order.
        KillMode = "mixed";
        ExecStartPre = "${pkgs.systemd}/bin/systemd-tmpfiles --user --create ${directories}";
        ExecStart = lib.concatStringsSep " " [
          "${start}"
          (lib.escapeShellArgs [ runtime state ])
          "${package}/bin/flow-nexus"
          "${package}/bin/flow-translator"
          # The frame's deadline, its capacity and the delay between tries;
          # then the nodes and the depth of a text.
          "10000 8388608 25 1048576 64"
        ];
        Restart = "on-failure";
        RestartSec = "2s";
      };
      Install.WantedBy = [ "default.target" ];
    };

    # Started with the graphical session, whose environment its panes' shells
    # are given, as the default herdr server is; the flow's programs come first
    # on their PATH.
    systemd.user.services."herdr-${cfg.place}-server" = {
      Unit = {
        Description = "Herdr at ${cfg.place}, with the threads of its Flow Nexus";
        X-SwitchMethod = "keep-old";
        After = [ "niri.service" ];
      };
      Service = {
        Type = "exec";
        Environment = [ "HERDR_CONFIG_PATH=${herdrConfiguration}" ];
        ExecStart = "${pkgs.coreutils}/bin/env PATH=${runtime}/flow/bin:\${PATH} ${herdr}/bin/herdr --session ${cfg.place} server";
      };
      Install.WantedBy = [ "graphical-session.target" ];
    };
  };
}
