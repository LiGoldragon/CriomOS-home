{
  config,
  horizon,
  inputs,
  lib,
  options,
  pkgs,
  ...
}:
let
  layout = {
    source = ".config/desktop/niri.kdl";
    checked = ".local/state/niri/desktop-layout.kdl";
    checker = "niri-desktop-layout";
    notifier = "niri-desktop-layout-notify";
  };

  # Use niri-flake's default renderer, including all settings from other Home modules.
  base = options.programs.niri.config.default;
  baseText = if builtins.isString base then base else inputs.niri-flake.lib.kdl.serialize.nodes base;
  python = pkgs.python3.withPackages (ps: [ ps.kdl-py ]);
  notify = pkgs.writeShellApplication {
    name = layout.notifier;
    runtimeInputs = [ pkgs.glib pkgs.libnotify ];
    text = ''
      # The pre-login check can finish before the notification daemon owns its name.
      gdbus wait --session org.freedesktop.Notifications
      if [[ -s "$1" ]]; then
        notify-send --app-name=Niri -- "Desktop layout was not applied" "$(<"$1")"
      fi
    '';
  };
in
lib.mkIf horizon.node.behavesAs.edge {
  programs.niri.config = ''
    include optional=true "~/${layout.checked}"
  '' + baseText;

  xdg.configFile."systemd/user/niri.service.d/desktop-layout.conf".text = ''
    [Unit]
    Wants=${layout.checker}.service
    After=${layout.checker}.service
  '';

  systemd.user.paths.${layout.checker} = {
    Unit.Description = "Watch the editable niri desktop layout";
    Path.PathChanged = "%h/${layout.source}";
    Install.WantedBy = [ "default.target" ];
  };

  systemd.user.services.${layout.checker} = {
    Unit = {
      Description = "Check and publish the niri desktop layout";
      # A burst of saves must not disable the path that checks later saves.
      StartLimitIntervalSec = 0;
    };
    Service = {
      Type = "oneshot";
      UMask = "0077";
      ExecStart = toString [
        "${python}/bin/python"
        "${./check-desktop-layout.py}"
        (lib.getExe config.programs.niri.package)
        (pkgs.writeText "niri-base.kdl" baseText)
        "%h/${layout.source}"
        "%h/${layout.checked}"
        "${pkgs.systemd}/bin/systemctl"
        "${layout.notifier}.service"
      ];
    };
  };

  systemd.user.services.${layout.notifier} = {
    Unit.Description = "Show the rejected niri desktop layout diagnostic";
    Service = {
      Type = "exec";
      ExecStart = "${lib.getExe notify} %h/${layout.checked}.error";
    };
  };
}
