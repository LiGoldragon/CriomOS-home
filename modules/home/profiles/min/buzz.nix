{ inputs, lib, pkgs, user, ... }:
let
  desktop = builtins.fromJSON (builtins.readFile ../../../../lib/buzz/desktop.json);
  adapter = builtins.fromJSON (builtins.readFile ../../../../owned-agents/claude-agent-acp/release.json);
  system = pkgs.stdenv.hostPlatform.system;
  packages = import ../../../../lib/buzz {
    pkgs = inputs.nixpkgs.legacyPackages.${system};
    rustOverlay = inputs.rust-overlay;
    desktopRustOverlay = inputs.buzz-desktop-rust;
  };
in
{
  # Package the client tools for supported targets; do not start anything.
  home.packages = builtins.attrValues packages ++ lib.optional (
    (user.isCodeDev or false) && builtins.hasAttr system adapter.assets
  ) inputs.self.packages.${system}.${adapter.name};
  xdg.mimeApps.defaultApplications = lib.mkIf (builtins.hasAttr desktop.launcher packages) (
    lib.genAttrs desktop.desktopMimeTypes (_: desktop.desktopEntry)
  );
}
