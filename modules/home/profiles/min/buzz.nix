{ inputs, pkgs, ... }:
let
  packages = import ../../../../lib/buzz {
    pkgs = inputs.nixpkgs.legacyPackages.${pkgs.stdenv.hostPlatform.system};
  };
in
{
  # Package the client tools for supported targets; do not start anything.
  home.packages = builtins.attrValues packages;
}
