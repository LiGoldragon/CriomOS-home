{
  lib,
  user ? null,
  ...
}:
let
  setters = user.microphoneVolumeSetters;
  alternatives = lib.concatMapStringsSep "|" lib.escapeRegex setters;
  matchBinary = binary: { "application.process.binary" = binary; };
  matches =
    [ (matchBinary null) ]
    ++ (
      if setters == [ ] then
        map matchBinary [ "" "!~^$" ]
      else
        [ (matchBinary "!~^(${alternatives})$") ]
    );
in
{
  config = lib.mkIf (user != null && user ? microphoneVolumeSetters) {
    xdg.configFile."pipewire/pipewire-pulse.conf.d/10-criomos-source-volume.conf".text =
      builtins.toJSON {
        "pulse.rules" = [
          {
            inherit matches;
            actions.quirks = [ "block-source-volume" ];
          }
        ];
      };
  };
}
