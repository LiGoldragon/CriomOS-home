# The declared Codex app-servers (codex-<slug>.nix, one per version) and
# the two pointers among them, as flow-current.nix points the bare flow at
# one Nexus.
#
# current names the version new sessions start on: ~/.local/bin/codex-next,
# the one stable path, links to its remote client, so a version change
# moves only that link, at activation, and no unit. A running app-server
# and its threads stay on their own version.
#
# flowSeat names the version Flow's Codex seats run on (flow-0670-codex.nix,
# herdr.nix): the home, socket and client Flow's
# memory names as its Codex endpoint, and Herdr's allowlist with it. It
# moves only together with Flow's own configuration of that endpoint, a
# Configure applied by hand, so it is its own pointer.
#
# path and authReadiness are what every app-server shares: the PATH its
# tool commands inherit, and how a version without its own login meets its
# auth.json (codex-app-server.nix).
{ config, lib, user, ... }:
let
  enabled = (import ../../../../lib/horizon-user.nix { inherit lib; }).sizeAtLeast user.size "Min";
  cfg = config.criomosHome.codexCurrent;
  servers = config.criomosHome.codexAppServers;
  slug = lib.types.strMatching "[0-9]+";
in
{
  imports = [
    ./codex-0171.nix
    ./codex-0174.nix
    ./codex-shared-lanes.nix
  ];

  # CriomOS sets this from the user's CodexCandidate capability
  # (userHomes.nix), under the name the one candidate had: it declares every
  # version's app-server, or none.
  options.criomosHome.codexNextCandidate.enable = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = "Declare the Codex app-servers, each version's (criomosHome.codex<slug>.enable), with their homes' activation.";
  };

  options.criomosHome.codexCurrent = {
    slug = lib.mkOption {
      type = slug;
      default = "0174";
      description = "The declared Codex version new sessions start on: ~/.local/bin/codex-next reaches its app-server.";
    };
    server = lib.mkOption {
      type = lib.types.attrs;
      readOnly = true;
      default = config.criomosHome."codex${cfg.slug}";
      description = "The current version's declaration.";
    };
  };

  options.criomosHome.codexAppServers = {
    flowSeat = lib.mkOption {
      type = slug;
      default = "0171";
      description = "The declared Codex version Flow's Codex seats run on: the endpoint Flow's memory names. It moves with Flow's own Configure, applied by hand.";
    };
    flowSeatServer = lib.mkOption {
      type = lib.types.attrs;
      readOnly = true;
      default = config.criomosHome."codex${servers.flowSeat}";
      description = "The Flow seat version's declaration.";
    };
    # The app-servers' PATH, which their tool commands inherit, so a bare
    # flow in one of their threads resolves through it. Null leaves the
    # units as they were, on the user manager's PATH.
    path = lib.mkOption {
      type = lib.types.nullOr (lib.types.listOf (lib.types.strMatching "/.+"));
      default = null;
      description = "Every app-server's PATH, in order; null passes the user manager's PATH through.";
    };
    # How the start of a version without its own login meets its auth.json.
    # copy, the default, copies a missing auth.json in from ~/.codex-next.
    # require copies nothing: the home must be a directory owned by the
    # user, and auth.json in it a regular file, not a symbolic link, owned by
    # the user with mode 600, or the app-server does not start.
    authReadiness = lib.mkOption {
      type = lib.types.enum [ "copy" "require" ];
      default = "copy";
      description = "copy: a missing auth.json is copied from ~/.codex-next before start; require: start only when the home and its auth.json are ready, copying nothing.";
    };
  };

  config = lib.mkIf (enabled && cfg.server.enable) {
    home.file.".local/bin/codex-next".source = cfg.server.remoteClientExecutable;
  };
}
