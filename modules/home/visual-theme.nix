{ lib, ... }:
let
  schemeType =
    with lib.types;
    oneOf [
      path
      lines
      attrs
    ];
  themeSwitchTimingType = lib.types.enum [
    "ExtremelyEarly"
    "VeryEarly"
    "Early"
    "OnTime"
    "Late"
    "VeryLate"
    "ExtremelyLate"
  ];
in
{
  options.criomosHome.visualTheme = {
    machinePlace = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "System-provided place file. Desktop overrides live in the user's own Chroma data directory.";
    };

    warmthSchedule = lib.mkOption {
      type = lib.types.lines;
      default = (import ../../lib/warm-screen.nix).schedule;
      description = "The Chroma WarmthSchedule Datom for this user's display.";
    };

    darkBase16Scheme = lib.mkOption {
      type = schemeType;
      default = ./ignis.yaml;
      description = "Base16 scheme Stylix uses for the dark visual theme.";
    };

    lightBase16Scheme = lib.mkOption {
      type = schemeType;
      default = ./ignis-light.yaml;
      description = "Base16 scheme Stylix uses for the light visual theme.";
    };

    lightThemeSwitchTiming = lib.mkOption {
      type = themeSwitchTimingType;
      default = "OnTime";
      description = "When Chroma switches to the light theme, relative to geolocated sunrise.";
    };

    darkThemeSwitchTiming = lib.mkOption {
      type = themeSwitchTimingType;
      default = "Early";
      description = "When Chroma switches to the dark theme, relative to geolocated sunset.";
    };
  };
}
