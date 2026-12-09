{
  config,
  inputs,
  lib,
  pkgs,
  user,
  ...
}:
let
  enabled = (import ../../../../lib/horizon-user.nix { inherit lib; }).sizeAtLeast user.size "Min";
  package = config.criomos.corePackages.codex;
  # The user's key here carrying StableCodex keeps the stable core Codex and its own account data.
  stableCodex = builtins.elem "StableCodex" user.capabilities;
  nextHome = "${config.home.homeDirectory}/.codex-next";
  codexStatusLine = builtins.fromJSON (builtins.readFile ./codex-status-line.json);
  statusMerge = inputs.hexis.lib.mkManagedConfig {
    inherit lib pkgs;
    hexis = inputs.hexis.packages.${pkgs.stdenv.hostPlatform.system}.default;
    file = "${nextHome}/config.toml";
    declared = { inherit (codexStatusLine) tui; };
    inherit (codexStatusLine) modes;
  };
  socket = "${nextHome}/app-server-control/app-server-control.sock";
  recoveryUnit = "codex-remote-control-next-recovery.service";
  serverPackage = config.criomos.corePackages.codexNextServer;
  prepare = pkgs.writeShellScript "codex-next-prepare" ''
    set -eu
    umask 077
    ${pkgs.coreutils}/bin/mkdir -p ${lib.escapeShellArg nextHome}
    ${pkgs.coreutils}/bin/chmod 700 ${lib.escapeShellArg nextHome}
    ${lib.optionalString (!stableCodex) ''
    # Bootstrap account data once; never share the mutable session database.
    for file in auth.json config.toml; do
      if [ ! -e ${lib.escapeShellArg nextHome}/"$file" ] && [ -f ${lib.escapeShellArg config.home.homeDirectory}/.codex/"$file" ]; then
        ${pkgs.coreutils}/bin/install -m600 ${lib.escapeShellArg config.home.homeDirectory}/.codex/"$file" ${lib.escapeShellArg nextHome}/"$file"
      fi
    done
    ''}
  '';
  client = pkgs.writeShellApplication {
    name = "codex-stable-remote";
    text = ''
      export CODEX_HOME=${lib.escapeShellArg nextHome}
      exec ${package}/bin/codex --remote ${lib.escapeShellArg "unix://${socket}"} "$@"
    '';
  };
  flowClient = pkgs.writeShellApplication {
    name = "codex-next-flow-client";
    text = ''
      export CODEX_HOME=${lib.escapeShellArg nextHome}
      exec ${package}/bin/codex "$@"
    '';
  };
in
{
  options.criomosHome.codexNext = {
    rawClientPackage = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = package;
      description = "Raw immutable next Codex package without endpoint selection.";
    };
    clientPackage = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = flowClient;
      description = "Immutable client wrapper for the next endpoint, the stable role.";
    };
    remoteClientPackage = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = client;
      description = "Administrative next client wrapper with the next remote endpoint preselected.";
    };
  };

  config = lib.mkIf enabled {
    home.packages = [ client ];
    # A new non-stable legacy home still inherits the standard Codex config
    # through the existing bootstrap. Apply the shared rule to existing files.
    home.activation.mergeCodexNextStatusLine = statusMerge // {
      data =
        if stableCodex then statusMerge.data else ''
          if test -f ${lib.escapeShellArg "${nextHome}/config.toml"}; then
            ${statusMerge.data}
          fi
        '';
    };
    systemd.user.services.codex-remote-control-next = {
      # The declared server is the single systemd owner of the next endpoint.
      # A transient `codex-remote-control-next-recovery.service` (systemd-run)
      # listening on the same socket is stopped before this unit starts,
      # and a socket still held by anything else ends in a bounded `failed`
      # state instead of an unbounded restart loop.
      Unit = {
        Description = "Codex Remote Control next server";
        # It serves the primary checkout; on a host where this user has none,
        # the unit is skipped rather than failing at its working directory.
        ConditionPathIsDirectory = "${config.home.homeDirectory}/primary";
        Conflicts = [ recoveryUnit ];
        After = [ recoveryUnit ];
        StartLimitIntervalSec = 60;
        StartLimitBurst = 5;
        X-SwitchMethod = "keep-old";
      };
      Service = {
        WorkingDirectory = "${config.home.homeDirectory}/primary";
        Environment = [ "CODEX_HOME=${nextHome}" ];
        ExecStartPre = "${prepare}";
        ExecStart = "${serverPackage}/bin/codex app-server --remote-control --listen unix://${socket}";
        UMask = "0077";
        LimitNOFILE = 524288;
        # The server holds the running Codex sessions: stopping it leaves them
        # running, and it is never restarted on its own or by an activation.
        KillMode = "process";
        Restart = "no";
      };
      Install.WantedBy = [ "default.target" ];
    };
  };
}
