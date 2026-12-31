{ horizon, inputs, lib, pkgs, ... }:
let
  desktop = builtins.fromJSON (builtins.readFile ../../../../lib/buzz/desktop.json);
  edge = horizon.node.behavesAs.edge;
  system = pkgs.stdenv.hostPlatform.system;
  packages = import ../../../../lib/buzz {
    pkgs = inputs.nixpkgs.legacyPackages.${system};
    rustOverlay = inputs.rust-overlay;
    desktopRustOverlay = inputs.buzz-desktop-rust;
  };
in
lib.mkMerge [
  (lib.mkIf (!edge) {
    home.packages = builtins.attrValues packages;
    xdg.mimeApps.defaultApplications = lib.mkIf (builtins.hasAttr desktop.launcher packages) (
      lib.genAttrs desktop.desktopMimeTypes (_: desktop.desktopEntry)
    );
  })
  (lib.mkIf edge {
    # Mask a system-supplied launcher without changing the application's data.
    xdg.dataFile."applications/${desktop.desktopEntry}".text = "[Desktop Entry]\nHidden=true\n";
  })
]
