{ horizon, lib, pkgs, user, ... }:
let
  sizeAtLeast = (import ../../../../lib/horizon-user.nix { inherit lib; }).sizeAtLeast user.size;
  recorder = pkgs.gnome-sound-recorder;
in
lib.mkIf (sizeAtLeast "Min" && horizon.node.behavesAs.edge) {
  home.packages = [ recorder ];
  home.file.".local/bin/gnome-sound-recorder".source = lib.getExe recorder;
  xdg.dataFile."applications/org.gnome.SoundRecorder.desktop".source =
    "${recorder}/share/applications/org.gnome.SoundRecorder.desktop";
}
