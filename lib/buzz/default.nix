{
  pkgs,
  rustOverlay,
  desktopRustOverlay,
  includeInfrastructure ? false,
}:
let
  desktop = builtins.fromJSON (builtins.readFile ./desktop.json);
  coreRelease = builtins.fromJSON (builtins.readFile ./core.json);
  system = pkgs.stdenv.hostPlatform.system;
  core = import ./core.nix { inherit pkgs rustOverlay; };
in
pkgs.lib.optionalAttrs (builtins.hasAttr system desktop.assets) {
  ${desktop.launcher} = import ./desktop.nix {
    inherit pkgs;
    release = desktop;
    rustOverlay = desktopRustOverlay;
  };
}
// pkgs.lib.optionalAttrs (builtins.elem system coreRelease.platforms) (
  { buzz-core = core; }
  // pkgs.lib.optionalAttrs includeInfrastructure { buzz-infrastructure = core.infrastructure; }
)
