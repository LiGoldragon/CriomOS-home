# The Communication Nexus at its place (vision:communication-nexus:0): the
# channel by which the machine reaches the living over Matrix, one Matrix
# thread per thing communicated; his reply in that thread comes back to the
# thread that asked through Flow, as a Living.
#
# One unit runs the pair launcher, which starts the daemon and its
# translator and hands each its bootstrap on standard input. The daemon's
# sockets, communication.sock and communication-meta.sock, and the
# translator's are in $XDG_RUNTIME_DIR/nexus/<place>/; its memory,
# communication.matrix, is in $XDG_STATE_HOME/nexus/<place>/. The place is
# declared by nexus-places.nix, so the unit names no RuntimeDirectory or
# StateDirectory and is ordered after the unit that makes the place.
#
# The clients are on PATH: communication, communication-meta and
# communication-mcp, each taking one datom. communication-mcp is the MCP
# server a thread without a shell reaches the Nexus through; its one datom
# holds its tool's texts, given by whatever starts it (Flow, once it hands
# configured MCP servers to its threads). Their place is read from ~/.config/nexus/communication.datom,
# `{ <place> }`, declared here. The Nexus's configuration (the credential's
# GoPass path and its reader, the living's Matrix id, the Flow program, the
# timings, the choosing) is state in its memory, set through
# communication-meta (see the communication-nexus README); Home sets none of
# it, so a setting changed while it runs is never undone by a restart.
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
  # The place's name and its two directories, as the pair launcher takes them.
  bootstrap = lib.escapeShellArg "{ «${cfg.place}» «${runtime}» «${state}» }";
  runtime = "%t/nexus/${cfg.place}";
  state = "%S/nexus/${cfg.place}";
  routes = "${state}/communication-ingress-routes.datom";
  # Its configuration is set at run time and outlives the Home generation
  # it came from, so the store paths its Matrix and its routes name (the
  # programs it runs) are rooted beside them.
  rootStorePaths = lib.escapeShellArgs [
    (import ../../../../lib/matrix-store-roots.nix { inherit lib pkgs; })
    "${state}/communication.store-roots"
    "${state}/communication.matrix"
    routes
  ];
  # A pair that was killed leaves its sockets behind, and its translator will
  # not start over them; they are cleared before each start and after each
  # stop. Every one of them is named for the Nexus.
  clearSockets = pkgs.writeShellScript "clear-communication-sockets" ''
    ${pkgs.coreutils}/bin/rm -f -- "$1"/communication.sock "$1"/communication-*.sock
  '';
  # The commands a person or a thread runs; the daemon and the translator run
  # only under the unit below.
  clients = pkgs.runCommand "communication-nexus-clients" { } ''
    mkdir -p $out/bin
    for client in communication communication-meta communication-mcp; do
      ln -s ${package}/bin/$client $out/bin/$client
    done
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
      default = "main";
      description = "The place the Communication Nexus runs at; one of criomosHome.nexusPlaces.places.";
    };
    unit = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = "communication-nexus";
      description = "The unit running the pair launcher.";
    };
    restartDelay = lib.mkOption {
      type = lib.types.str;
      default = "2s";
      description = "Delay after a failure before the pair is started again.";
    };
    package = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = package;
    };
    clients = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = clients;
      description = "communication, communication-meta and communication-mcp, on PATH.";
    };
  };

  config = lib.mkIf (sizeAtLeast "Min" && cfg.enable) {
    assertions = [
      {
        assertion = builtins.elem cfg.place places.places;
        message = "criomosHome.communicationNexus.place ${cfg.place} is not one of criomosHome.nexusPlaces.places.";
      }
    ];
    home.packages = [ clients ];
    # The clients' configuration: the place they reach.
    xdg.configFile."nexus/communication.datom".text = ''
      { ${cfg.place} }
    '';
    systemd.user.services.${cfg.unit} = {
      Unit = {
        Description = "Communication Nexus at ${cfg.place}";
        # Leave the serving pair and its live intake alone during Home switches.
        X-SwitchMethod = "keep-old";
        After = [ places.unit ];
      };
      Service = {
        Type = "exec";
        UMask = "0077";
        # The launcher stops its children in order; only it receives SIGTERM.
        KillMode = "mixed";
        KillSignal = "SIGTERM";
        Environment = [
          "COMMUNICATION_INGRESS_ROUTES_FILE=${routes}"
          "COMMUNICATION_INITIAL_INTAKE=Open"
        ];
        ExecStartPre = [
          "${clearSockets} ${runtime}"
          rootStorePaths
        ];
        ExecStart = "${package}/bin/communication-pair ${bootstrap}";
        ExecStopPost = "${clearSockets} ${runtime}";
        Restart = "on-failure";
        RestartSec = cfg.restartDelay;
      };
      Install.WantedBy = [ "default.target" ];
    };
  };
}
