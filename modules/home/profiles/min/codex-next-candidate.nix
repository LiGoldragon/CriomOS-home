{ config, inputs, lib, pkgs, user, ... }:
let
  enabled = (import ../../../../lib/horizon-user.nix { inherit lib; }).sizeAtLeast user.size "Min";
  cfg = config.criomosHome.codexNextCandidate;
  package = pkgs.callPackage ../../../../owned-agents/codex-next-candidate { };
  # Unit names and state directories need the derivation identity, but a
  # systemd filename cannot retain the derivation's store-path context.
  hash = builtins.unsafeDiscardStringContext (builtins.substring 0 12 (builtins.baseNameOf package.drvPath));
  candidateHome = "${config.home.homeDirectory}/.codex-next-${hash}";
  socket = "${candidateHome}/app-server-control/app-server-control.sock";
  unit = "codex-remote-control-next-${hash}";
  # The future `codex-next` command is the only launcher selecting the new,
  # hash-identified candidate endpoint.  Plain `codex` remains on stable.
  client = pkgs.writeShellApplication { name = "codex-next"; text = ''export CODEX_HOME=${lib.escapeShellArg candidateHome}; exec ${package}/bin/codex --remote ${lib.escapeShellArg "unix://${socket}"} "$@"''; };
  flowClient = pkgs.writeShellApplication { name = "codex-next-flow-client"; text = ''export CODEX_HOME=${lib.escapeShellArg candidateHome}; exec ${package}/bin/codex "$@"''; };
  # The readiness check reads only the type, owner and mode of the home and
  # of its auth.json, by test and stat; it opens no file and copies,
  # creates and changes nothing. Any other state exits non-zero, so the
  # app-server does not start.
  authReadinessCheck = pkgs.writeShellApplication {
    name = "codex-next-auth-readiness";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      home=$1
      auth=$home/auth.json
      uid=$(id -u)
      fail() { printf 'codex-next auth readiness: %s\n' "$1" >&2; exit 1; }
      [ ! -L "$home" ] || fail "$home is a symbolic link"
      [ -d "$home" ] || fail "$home is not a directory"
      [ "$(stat -c %u -- "$home")" = "$uid" ] || fail "$home is not owned by uid $uid"
      [ ! -L "$auth" ] || fail "$auth is a symbolic link"
      [ -f "$auth" ] || fail "$auth is missing or not a regular file"
      [ "$(stat -c %u -- "$auth")" = "$uid" ] || fail "$auth is not owned by uid $uid"
      [ "$(stat -c %a -- "$auth")" = 600 ] || fail "$auth does not have mode 600"
    '';
  };
  authPreparation = {
    copy = "${pkgs.bash}/bin/bash -c 'set -eu; mkdir -p ${candidateHome}; for f in auth.json; do if [ ! -e ${candidateHome}/$f ] && [ -f ${config.home.homeDirectory}/.codex-next/$f ]; then install -m600 ${config.home.homeDirectory}/.codex-next/$f ${candidateHome}/$f; fi; done'";
    require = "${authReadinessCheck}/bin/codex-next-auth-readiness ${candidateHome}";
  };
in {
  options.criomosHome.codexNextCandidate = {
    enable = lib.mkOption { type = lib.types.bool; default = true; description = "Declare the candidate service and its candidate-home activation."; };
    package = lib.mkOption { type = lib.types.package; readOnly = true; default = package; };
    hash = lib.mkOption { type = lib.types.str; readOnly = true; default = hash; };
    clientPackage = lib.mkOption { type = lib.types.package; readOnly = true; default = flowClient; };
    homeDirectory = lib.mkOption { type = lib.types.str; readOnly = true; default = candidateHome; description = "The candidate endpoint's CODEX_HOME."; };
    socket = lib.mkOption { type = lib.types.str; readOnly = true; default = socket; description = "The candidate app-server's control socket."; };
    remoteClientPackage = lib.mkOption { type = lib.types.package; readOnly = true; default = client; };
    unit = lib.mkOption { type = lib.types.str; readOnly = true; default = unit; };
    # The app-server's PATH, which its tool commands inherit, so a bare
    # flow in one of its threads resolves through it. Null leaves the unit
    # as it was, on the user manager's PATH.
    path = lib.mkOption { type = lib.types.nullOr (lib.types.listOf (lib.types.strMatching "/.+")); default = null; description = "The app-server's PATH, in order; null passes the user manager's PATH through."; };
    # How the app-server's start meets its auth.json. copy, the default,
    # leaves the unit as it was: a missing auth.json is copied in from
    # ~/.codex-next. require copies nothing: the home must be a directory
    # owned by the user, and auth.json in it a regular file, not a symbolic
    # link, owned by the user with mode 600, or the app-server does not start.
    authReadiness = lib.mkOption { type = lib.types.enum [ "copy" "require" ]; default = "copy"; description = "copy: a missing auth.json is copied from ~/.codex-next before start; require: start only when the home and its auth.json are ready, copying nothing."; };
    # Settings merged into the home's config.toml beside the permission
    # defaults, by the same managed merge: declared keys win, every key not
    # declared stays as Codex or the living left it. Empty leaves the merge
    # as it was. hexis retracts no key: dropping one leaves its last value
    # in the file, so going back declares the earlier value explicitly.
    configuration = lib.mkOption { type = lib.types.attrsOf lib.types.anything; default = { }; description = "Extra config.toml settings for the candidate home, merged with the permission defaults."; };
  };
  config = lib.mkIf (enabled && cfg.enable) {
    home.packages = [ client ];
    # The app-used home gets the same permission defaults as ~/.codex and
    # ~/.codex-next; without them its threads ran on-request and asked the
    # living (24 prompts on 2026-09-30, flow 28d847 inventory).
    home.activation.mergeCodexNextCandidatePermissionDefaults = inputs.hexis.lib.mkManagedConfig {
      inherit lib pkgs;
      hexis = inputs.hexis.packages.${pkgs.stdenv.hostPlatform.system}.default;
      file = "${candidateHome}/config.toml";
      declared = lib.recursiveUpdate (import ./codex-permission-defaults.nix) cfg.configuration;
      modes = { };
    };
    systemd.user.services.${unit} = { Unit.Description = "Codex Remote Control next candidate ${hash}"; Service = { WorkingDirectory = "${config.home.homeDirectory}/primary"; Environment = [ "CODEX_HOME=${candidateHome}" ] ++ lib.optional (cfg.path != null) "PATH=${lib.concatStringsSep ":" cfg.path}"; ExecStartPre = authPreparation.${cfg.authReadiness}; ExecStart = "${package}/bin/codex app-server --remote-control --listen unix://${socket}"; UMask = "0077"; LimitNOFILE = 524288; Restart = "on-failure"; RestartSec = "2s"; }; Install.WantedBy = [ "default.target" ]; };
  };
}
