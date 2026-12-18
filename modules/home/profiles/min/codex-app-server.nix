# A Codex app-server of one version, as flow-nexus-place.nix is a Flow
# Nexus of one: `version` is the dotted release (0.177.3), `slug` the same
# without its dots (01773). Each declared version is its own unit, its own
# CODEX_HOME and its own control socket, built from its own release manifest
# (owned-agents/codex/releases/<version>.json), so a newer release adds a
# version beside the running ones and changes none of them. A version's
# threads live in its own home and are served by its own app-server; an
# activation leaves a running app-server as it is (keep-old).
#
# Which version the convenience client reaches is codex-current.nix's pointer.
#
# A version is named by its slug: unit codex-app-server-<slug>, home
# ~/.codex-<slug>, Herdr client codex-<slug>-flow-client. It has its own
# login: it copies no auth.json, and its unit starts only once the living's
# login (`codex-<slug>-flow-client login`) has written <home>/auth.json,
# and its home then passes the readiness check.
#
{
  version,
  slug,
  managedSettings ? { },
  sharedAuthLink ? null,
  install ? { WantedBy = [ "default.target" ]; },
  loginTarget ? null,
}:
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
  optionName = "codex${slug}";
  cfg = config.criomosHome.${optionName};
  servers = config.criomosHome.codexAppServers;
  package = pkgs.callPackage ../../../../owned-agents/codex {
    codexRelease = ../../../../owned-agents/codex/releases + "/${version}.json";
  };
  unit = "codex-app-server-${slug}";
  description = "Codex app-server ${version}";
  flowClientName = "codex-${slug}-flow-client";
  codexHome = "${config.home.homeDirectory}/.codex-${slug}";
  codexStatusLine = builtins.fromJSON (builtins.readFile ./codex-status-line.json);
  declared = lib.recursiveUpdate (
    (import ./codex-permission-defaults.nix) // { inherit (codexStatusLine) tui; }
  ) (managedSettings.declared or { });
  declaredModes = codexStatusLine.modes // (managedSettings.modes or { });
  socket = "${codexHome}/app-server-control/app-server-control.sock";
  # The versioned remote client, `codex-<version>`, reaching this version's
  # app-server; ~/.local/bin/codex-next is the current version's.
  remoteClient = pkgs.writeShellApplication {
    name = "codex-${version}";
    text = ''export CODEX_HOME=${lib.escapeShellArg codexHome}; exec ${package}/bin/codex --remote ${lib.escapeShellArg "unix://${socket}"} "$@"'';
  };
  # This version's Codex on its own home, without the app-server: the client
  # a Herdr Codex seat runs, and the one that logs in.
  flowClient = pkgs.writeShellApplication {
    name = flowClientName;
    text = ''export CODEX_HOME=${lib.escapeShellArg codexHome}; exec ${package}/bin/codex "$@"'';
  };
  # The approved auth target outlives the retired server and is independent
  # of the user-facing current client.
  sharedAuthTarget =
    if sharedAuthLink != null && lib.elem sharedAuthLink.capability (user.capabilities or [ ]) then
      (import ./codex-legacy-endpoint.nix { inherit pkgs; inherit (config.home) homeDirectory; }).authFile
    else
      null;
  # These checks only inspect path metadata. They do not open, copy or
  # change the authentication file.
  authHomeCheck = ''
    home=$1
    auth=$home/auth.json
    uid=$(id -u)
    fail() { printf 'codex-next auth readiness: %s\n' "$1" >&2; exit 1; }
    [ ! -L "$home" ] || fail "$home is a symbolic link"
    [ -d "$home" ] || fail "$home is not a directory"
    [ "$(stat -c %u -- "$home")" = "$uid" ] || fail "$home is not owned by uid $uid"
  '';
  authReadinessCheck = pkgs.writeShellApplication {
    name = "codex-next-auth-readiness";
    runtimeInputs = [ pkgs.coreutils ];
    text = authHomeCheck + ''
      [ ! -L "$auth" ] || fail "$auth is a symbolic link"
      [ -f "$auth" ] || fail "$auth is missing or not a regular file"
      [ "$(stat -c %u -- "$auth")" = "$uid" ] || fail "$auth is not owned by uid $uid"
      [ "$(stat -c %a -- "$auth")" = 600 ] || fail "$auth does not have mode 600"
    '';
  };
  sharedAuthReadinessCheck = pkgs.writeShellApplication {
    name = "codex-shared-auth-readiness";
    runtimeInputs = [ pkgs.coreutils ];
    text = authHomeCheck + ''
      target=$2
      [[ "$target" = /* ]] || fail 'approved target is not absolute'
      [ -L "$auth" ] || fail 'expected the declared auth symlink'
      [ "$(stat -c '%u %h' -- "$auth")" = "$uid 1" ] || fail 'auth link owner or link count differs'
      IFS= read -r -d "" direct < <(readlink -z -- "$auth") || fail 'cannot read auth link'
      [ "$direct" = "$target" ] || fail 'auth link is not the approved absolute target'
      IFS= read -r -d "" resolved < <(realpath -ez -- "$auth") || fail 'auth target is missing'
      [ "$resolved" = "$target" ] || fail 'auth target path is not canonical'
      if [ -L "$target" ] || [ ! -f "$target" ]; then
        fail 'auth target is not a non-symlink regular file'
      fi
      [ "$(stat -c '%u %a %h' -- "$target")" = "$uid 600 1" ] || fail 'auth target owner, mode or link count differs'
    '';
  };
  authPreparation =
    if sharedAuthTarget != null then
      lib.escapeShellArgs [
        "${sharedAuthReadinessCheck}/bin/codex-shared-auth-readiness"
        codexHome
        sharedAuthTarget
      ]
    else
      "${authReadinessCheck}/bin/codex-next-auth-readiness ${codexHome}";
in
{
  options.criomosHome.${optionName} = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = config.criomosHome.codexNextCandidate.enable;
      defaultText = lib.literalExpression "config.criomosHome.codexNextCandidate.enable";
      description = "Declare Codex ${version}'s app-server, its home's permission defaults and its clients.";
    };
    version = lib.mkOption { type = lib.types.str; readOnly = true; default = version; };
    package = lib.mkOption { type = lib.types.package; readOnly = true; default = package; };
    unit = lib.mkOption { type = lib.types.str; readOnly = true; default = unit; };
    homeDirectory = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = codexHome;
      description = "This version's CODEX_HOME, where its threads live.";
    };
    socket = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = socket;
      description = "This version's app-server control socket.";
    };
    clientPackage = lib.mkOption { type = lib.types.package; readOnly = true; default = flowClient; };
    clientExecutable = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = "${flowClient}/bin/${flowClientName}";
      description = "This version's Codex on its own home, without the app-server: the executable a Herdr Codex seat runs.";
    };
    remoteClientPackage = lib.mkOption { type = lib.types.package; readOnly = true; default = remoteClient; };
    remoteClientExecutable = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = "${remoteClient}/bin/codex-${version}";
      description = "The client reaching this version's app-server.";
    };
  };
  config = lib.mkIf (enabled && cfg.enable) {
    home.packages = [ remoteClient flowClient ];
    # Every app-server home gets the same permission defaults as ~/.codex
    # and ~/.codex-next; without them its threads ran on-request and asked
    # the living (24 prompts on 2026-09-30, flow 28d847 inventory).
    home.activation."mergeCodex${slug}PermissionDefaults" = inputs.hexis.lib.mkManagedConfig {
      inherit lib pkgs;
      hexis = inputs.hexis.packages.${pkgs.stdenv.hostPlatform.system}.default;
      file = "${codexHome}/config.toml";
      inherit declared;
      modes = declaredModes;
    };
    # Put the login dependency on the target. A wants symlink in the
    # generation's unit directory would make sd-switch start an inactive lane.
    xdg.configFile = lib.optionalAttrs (loginTarget != null) {
      "systemd/user/${loginTarget}.d/${unit}.conf".text = ''
        [Unit]
        Wants=${unit}.service
      '';
    };
    # keep-old: an activation leaves the app-server, and every Codex seat's
    # turn it runs, as it is; a changed unit takes effect at its next start (dp6u).
    systemd.user.services.${unit} = {
      Unit = {
        Description = description;
        "X-SwitchMethod" = "keep-old";
        # Skipped, not failed, until the living's login writes it.
        ConditionPathExists = "${codexHome}/auth.json";
      };
      Service = {
        WorkingDirectory = "${config.home.homeDirectory}/primary";
        Environment = [
          "CODEX_HOME=${codexHome}"
        ]
        ++ lib.optional (servers.path != null) "PATH=${lib.concatStringsSep ":" servers.path}";
        ExecStartPre = authPreparation;
        ExecStart = "${package}/bin/codex app-server --remote-control --listen unix://${socket}";
        UMask = "0077";
        LimitNOFILE = 524288;
        Restart = "on-failure";
        RestartSec = "2s";
      };
      Install = install;
    };
  };
}
