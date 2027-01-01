# The ended-account sweep for the stock Flow of this Home: its settings are
# the data beside it. The directory of the old hand-linked units is under
# the home directory.
{ config, lib, ... }:
let
  data = builtins.fromJSON (builtins.readFile ./ended-archive-local.json);
in
{
  config.criomosHome.endedArchive = lib.mkIf config.criomosHome.flowAgentStack.enable {
    inherit (data) carrierRevision enable flowUnit;
    carrierDirectory = "${config.home.homeDirectory}/${data.carrierDirectory}";
    legacyUnitDirectory = "${config.home.homeDirectory}/${data.legacyUnitDirectory}";
  };
}
