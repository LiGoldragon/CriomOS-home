{ inputs, lib, pkgs, ... }:
let
  desktop = builtins.fromJSON (builtins.readFile ../../../../lib/buzz/desktop.json);
  packages = import ../../../../lib/buzz {
    pkgs = inputs.nixpkgs.legacyPackages.${pkgs.stdenv.hostPlatform.system};
    rustOverlay = inputs.rust-overlay;
    desktopRustOverlay = inputs.buzz-desktop-rust;
  };
in
{
  # Package the client tools for supported targets; do not start anything.
  home.packages = builtins.attrValues packages;
  xdg.mimeApps.defaultApplications = lib.mkIf (builtins.hasAttr desktop.launcher packages) (
    lib.genAttrs desktop.desktopMimeTypes (_: desktop.desktopEntry)
  );
}
