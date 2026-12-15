# The convenience client points to one of the declared shared Codex releases.
# Moving this pointer changes only the client link, never the serving unit.
{ config, lib, user, ... }:
let
  enabled = (import ../../../../lib/horizon-user.nix { inherit lib; }).sizeAtLeast user.size "Min";
  cfg = config.criomosHome.codexCurrent;
  declaration = builtins.fromJSON (builtins.readFile ./codex-shared-lanes.json);
  slug = lib.types.strMatching "[0-9]+";
in
{
  imports = [ ./codex-shared-lanes.nix ];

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
      default = declaration.current;
      description = "The declared Codex version reached by ~/.local/bin/codex-next.";
    };
    server = lib.mkOption {
      type = lib.types.attrs;
      readOnly = true;
      default = config.criomosHome."codex${cfg.slug}";
      description = "The current version's declaration.";
    };
  };

  options.criomosHome.codexAppServers = {
    # The app-servers' PATH, which their tool commands inherit, so a bare
    # flow in one of their threads resolves through it. Null leaves the
    # units as they were, on the user manager's PATH.
    path = lib.mkOption {
      type = lib.types.nullOr (lib.types.listOf (lib.types.strMatching "/.+"));
      default = null;
      description = "Every app-server's PATH, in order; null passes the user manager's PATH through.";
    };
  };

  config = lib.mkIf (enabled && cfg.server.enable) {
    home.file.".local/bin/codex-next".source = cfg.server.remoteClientExecutable;
  };
}
