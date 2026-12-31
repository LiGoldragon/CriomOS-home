{ horizon, lib, pkgs, user, ... }:
let
  sizeAtLeast = (import ../../../../lib/horizon-user.nix { inherit lib; }).sizeAtLeast user.size;
  source = ../../../../packages/tonearm;
  release = builtins.fromJSON (builtins.readFile (source + "/release.json"));
  tonearm = pkgs.callPackage source { };
  entry = pkgs.runCommand release.desktopId { } ''
    substitute "${tonearm}/share/applications/${release.desktopId}" "$out" \
      --replace-fail 'Exec=${tonearm.meta.mainProgram}' 'Exec=${lib.getExe tonearm}'
  '';
in
lib.mkIf (sizeAtLeast "Medium" && horizon.node.behavesAs.edge) {
  home.packages = [ tonearm ];
  xdg.dataFile."applications/${release.desktopId}".source = entry;
}
