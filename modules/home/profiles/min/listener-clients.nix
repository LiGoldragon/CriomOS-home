# A v5 client reaches only the v5 sockets in the state directory. The old
# Home addresses its pair under XDG_RUNTIME_DIR and never uses these sockets.
{ inputs, pkgs }:
let
  placeName = "listener";
  place = ''
    LISTENER_PLACE="''${XDG_STATE_HOME:-$HOME/.local/state}/nexus/${placeName}"
  '';
  packages = inputs.listener.packages.${pkgs.stdenv.hostPlatform.system};
  package = packages.default;
  command =
    name: socket:
    pkgs.writeShellScriptBin name ''
      ${place}
      exec ${package}/bin/listener "$LISTENER_PLACE/${socket}" "$@"
    '';
in
{
  inherit
    placeName
    place
    packages
    package
    ;
  ordinary = command "listener" "translator";
  meta = command "listener-meta" "translator-meta";
}
