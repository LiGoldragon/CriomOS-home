{ config, lib, pkgs, ... }:
let
  cfg = config.criomosHome.batteryWarning;
  package = pkgs.callPackage ../../../../packages/battery-warning { };
  userLevels = "${config.xdg.configHome}/battery-warning/levels.json";
  configuration = pkgs.writeText "battery-warning.json" (builtins.toJSON cfg.settings);
  inherit (cfg.settings.presentations) normal urgent;
  colors = config.lib.stylix.colors.withHashtag;
in
{
  options.criomosHome.batteryWarning = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = config.services.mako.enable;
      description = "Present battery warnings on desktop sessions with a present system battery.";
    };
    settings = lib.mkOption {
      type = (pkgs.formats.json { }).type;
      default = builtins.fromJSON (builtins.readFile ./battery-warning.json);
      description = "Battery levels, their dismissal, and their presentation.";
    };
    package = lib.mkOption { type = lib.types.package; readOnly = true; default = package; };
  };
  config = lib.mkIf cfg.enable {
    home.packages = [ package ];
    xdg.configFile."battery-warning/configuration.json".source = configuration;
    services.mako.extraConfig = lib.mkAfter ''
      [category="${normal.category}"]
      ignore-timeout=0
      on-button-left=dismiss

      [category="${urgent.category}"]
      ignore-timeout=0
      invisible=0
      on-button-left=dismiss
      layer=overlay
      border-color=${colors.base08}
      ${lib.concatStringsSep "\n" (lib.mapAttrsToList (key: value: "${key}=${toString value}") urgent.style)}
    '';
    systemd.user.services.battery-warning = {
      Unit = {
        Description = "UPower battery warning lifecycle";
        PartOf = [ "graphical-session.target" ];
      };
      Service = {
        Type = "simple";
        ExecStart = "${package}/bin/battery-warning run ${configuration} --user-levels ${lib.escapeShellArg userLevels}";
      };
      Install.WantedBy = [ "graphical-session.target" ];
    };
  };
}
