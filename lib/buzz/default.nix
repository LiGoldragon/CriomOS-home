{ pkgs }:
let
  desktop = builtins.fromJSON (builtins.readFile ./desktop.json);
in
pkgs.lib.optionalAttrs (builtins.hasAttr pkgs.stdenv.hostPlatform.system desktop.assets) {
  ${desktop.launcher} = import ./desktop.nix {
    inherit pkgs;
    release = desktop;
  };
}
