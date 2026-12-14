# A staged release can be proven beside the serving one without changing
# a route or enabling another unit. Retiring a release removes its data row.
{ config, lib, user, ... }:
let
  declaration = builtins.fromJSON (builtins.readFile ./codex-shared-lanes.json);
  inherit (declaration) releases;
  servers = config.criomosHome;
  enabled =
    servers.codexNextCandidate.enable
    && lib.elem declaration.sharedAuthLink.capability (user.capabilities or [ ]);
  option = release: "codex${release.slug}";
in
{
  imports = map (release: import ./codex-app-server.nix (
    release // { inherit (declaration) managedSettings sharedAuthLink install; }
  )) releases;

  options.criomosHome.codexSharedLanes.clientExecutables = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    readOnly = true;
    description = "Matched clients for the enabled shared Codex releases, in declaration order.";
    default = map (release: servers.${option release}.clientExecutable) (
      lib.filter (release: servers.${option release}.enable) releases
    );
  };

  config.criomosHome = lib.listToAttrs (map (release: {
    name = option release;
    value.enable = lib.mkDefault enabled;
  }) releases);
}
