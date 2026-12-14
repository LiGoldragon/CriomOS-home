# A Codex app-server of one version, as flow-nexus-place.nix is a Flow
# Nexus of one: `version` is the dotted release (0.174.0), `slug` the same
# without its dots (0174). Each declared version is its own unit, its own
# CODEX_HOME and its own control socket, built from its own release manifest
# (owned-agents/codex/releases/<version>.json), so a newer release adds a
# version beside the running ones and changes none of them. A version's
# threads live in its own home and are served by its own app-server; an
# activation leaves a running app-server as it is (keep-old).
#
# Which version new sessions start on is codex-current.nix's pointer, and
# which one Flow's Codex seats run on is its flowSeat.
#
# A version is named by its slug: unit codex-app-server-<slug>, home
# ~/.codex-<slug>, Herdr client codex-<slug>-flow-client. It has its own
# login: it copies no auth.json, and its unit starts only once the living's
# login (`codex-<slug>-flow-client login`) has written <home>/auth.json,
# and its home then passes the readiness check.
#
# A version declared before this naming (legacyIdentity) keeps the names it
# runs under, after the identity it was given, per system: unit
# codex-remote-control-next-<identity>, home ~/.codex-next-<identity>, Herdr
# client codex-next-flow-client. On a system the map does not name, the
# identity is the first twelve characters of its package's derivation, as
# it was. Such a version takes the shared authReadiness (codex-current.nix):
# copy, a missing auth.json copied in from ~/.codex-next, or require.
#
# endpoint, when given, is another app-server of the same version, held as
# data (codex-shellfree.json): its option suffix, the stem of its unit and
# clients, the stem of its home, its description, the whole configuration
# its home declares, each key's hexis mode, and the directories under the
# user's home it trusts. Unit and clients are <stem>-<slug>, the remote
# client <stem>-<version>, the home <home>-<slug>; it has its own login.
# Without it, the version's app-server is the shared one, on the permission
# defaults and the status line.
{
  version,
  slug,
  legacyIdentity ? null,
  endpoint ? null,
  managedSettings ? { },
  sharedAuthLink ? null,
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
  given = endpoint != null;
  optionName = "codex${slug}" + lib.optionalString given endpoint.name;
  cfg = config.criomosHome.${optionName};
  servers = config.criomosHome.codexAppServers;
  package = pkgs.callPackage ../../../../owned-agents/codex {
    codexRelease = ../../../../owned-agents/codex/releases + "/${version}.json";
  };
  legacy = legacyIdentity != null;
  # A unit name and a home need the derivation identity, but a systemd
  # filename cannot retain the derivation's store-path context.
  identity =
    legacyIdentity.${pkgs.stdenv.hostPlatform.system}
      or (builtins.unsafeDiscardStringContext (builtins.substring 0 12 (builtins.baseNameOf package.drvPath)));
  unit =
    if legacy then "codex-remote-control-next-${identity}"
    else if given then "${endpoint.stem}-${slug}"
    else "codex-app-server-${slug}";
  home =
    if legacy then ".codex-next-${identity}"
    else if given then "${endpoint.home}-${slug}"
    else ".codex-${slug}";
  description =
    if legacy then "Codex Remote Control next candidate ${identity}"
    else if given then "${endpoint.description}, ${version}"
    else "Codex app-server ${version}";
  flowClientName =
    if legacy then "codex-next-flow-client"
    else if given then "${endpoint.stem}-${slug}-flow-client"
    else "codex-${slug}-flow-client";
  remoteClientName = if given then "${endpoint.stem}-${version}" else "codex-${version}";
  ownLogin = !legacy;
  codexHome = "${config.home.homeDirectory}/${home}";
  codexStatusLine = builtins.fromJSON (builtins.readFile ./codex-status-line.json);
  # What this endpoint's home declares, and each key's hexis mode.
  baseDeclared =
    if given then
      endpoint.configuration
      // {
        projects = lib.genAttrs (map (directory: "${config.home.homeDirectory}/${directory}") endpoint.trustedDirectories) (
          _: { trust_level = "trusted"; }
        );
      }
    else
      (import ./codex-permission-defaults.nix) // { inherit (codexStatusLine) tui; };
  declared = lib.recursiveUpdate baseDeclared (managedSettings.declared or { });
  declaredModes = (if given then endpoint.modes else codexStatusLine.modes) // (managedSettings.modes or { });
  socket = "${codexHome}/app-server-control/app-server-control.sock";
  # The versioned remote client, `codex-<version>`, reaching this version's
  # app-server; ~/.local/bin/codex-next is the current version's.
  remoteClient = pkgs.writeShellApplication {
    name = remoteClientName;
    text = ''export CODEX_HOME=${lib.escapeShellArg codexHome}; exec ${package}/bin/codex --remote ${lib.escapeShellArg "unix://${socket}"} "$@"'';
  };
  # This version's Codex on its own home, without the app-server: the client
  # a Herdr Codex seat runs, and the one that logs in.
  flowClient = pkgs.writeShellApplication {
    name = flowClientName;
    text = ''export CODEX_HOME=${lib.escapeShellArg codexHome}; exec ${package}/bin/codex "$@"'';
  };
  # A link grant belongs to this declaration and cohort, never to the
  # mutable current or Flow seat pointer. The exact companion's home is
  # derived from its own declaration, including its per-platform identity.
  sharedAuthTarget =
    if sharedAuthLink != null && lib.elem sharedAuthLink.capability (user.capabilities or [ ]) then
      "${config.criomosHome."codex${sharedAuthLink.targetSlug}".homeDirectory}/auth.json"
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
  authPreparation = {
    copy = "${pkgs.bash}/bin/bash -c 'set -eu; mkdir -p ${codexHome}; for f in auth.json; do if [ ! -e ${codexHome}/$f ] && [ -f ${config.home.homeDirectory}/.codex-next/$f ]; then install -m600 ${config.home.homeDirectory}/.codex-next/$f ${codexHome}/$f; fi; done'";
    require = "${authReadinessCheck}/bin/codex-next-auth-readiness ${codexHome}";
    requireSharedLink = lib.escapeShellArgs [
      "${sharedAuthReadinessCheck}/bin/codex-shared-auth-readiness"
      codexHome
      sharedAuthTarget
    ];
  };
  authReadiness =
    if sharedAuthTarget != null then "requireSharedLink"
    else if ownLogin then "require"
    else servers.authReadiness;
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
      default = "${remoteClient}/bin/${remoteClientName}";
      description = "The client reaching this version's app-server.";
    };
  };
  config = lib.mkIf (enabled && cfg.enable) {
    # A version with its own login carries the client that logs in.
    home.packages = [ remoteClient ] ++ lib.optional ownLogin flowClient;
    # Every app-server home gets the same permission defaults as ~/.codex
    # and ~/.codex-next; without them its threads ran on-request and asked
    # the living (24 prompts on 2026-09-30, flow 28d847 inventory).
    home.activation."mergeCodex${slug}${lib.optionalString given endpoint.name}PermissionDefaults" = inputs.hexis.lib.mkManagedConfig {
      inherit lib pkgs declared;
      hexis = inputs.hexis.packages.${pkgs.stdenv.hostPlatform.system}.default;
      file = "${codexHome}/config.toml";
      modes = declaredModes;
    };
    # keep-old: an activation leaves the app-server, and every Codex seat's
    # turn it runs, as it is; a changed unit takes effect at its next start (dp6u).
    systemd.user.services.${unit} = {
      Unit = {
        Description = description;
        "X-SwitchMethod" = "keep-old";
      }
      // lib.optionalAttrs ownLogin {
        # Skipped, not failed, until the living's login writes it.
        ConditionPathExists = "${codexHome}/auth.json";
      };
      Service = {
        WorkingDirectory = "${config.home.homeDirectory}/primary";
        Environment = [
          "CODEX_HOME=${codexHome}"
        ]
        ++ lib.optional (servers.path != null) "PATH=${lib.concatStringsSep ":" servers.path}";
        ExecStartPre = authPreparation.${authReadiness};
        ExecStart = "${package}/bin/codex app-server --remote-control --listen unix://${socket}";
        UMask = "0077";
        LimitNOFILE = 524288;
        Restart = "on-failure";
        RestartSec = "2s";
      };
      Install.WantedBy = [ "default.target" ];
    };
  };
}
