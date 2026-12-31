# He is back at the screen: one event for the user's services, whatever part of
# the desktop saw him. Three do: his login, the first touch after the screen
# went off for want of one, and the unlocking.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.criomos.returned;
  tell = "${pkgs.systemd}/bin/systemctl --user start ${cfg.unit}.service";
in
{
  options.criomos.returned = {
    unit = lib.mkOption {
      type = lib.types.str;
      default = "criomos-returned";
      description = "Name of the user service that is started each time he comes back.";
    };
    login = lib.mkOption {
      type = lib.types.str;
      default = "graphical-session.target";
      description = "User unit by which a login brings him to the screen.";
    };
    told = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "User units that are told of it: each is reloaded if it runs, and left as it is if it does not.";
    };
    lockedHint = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [
        "org.freedesktop.login1"
        "/org/freedesktop/login1/session/auto"
        "org.freedesktop.login1.Session"
        "LockedHint"
      ];
      description = "Property on the system bus that says whether his screen is locked.";
    };
    touched = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = "${pkgs.writeShellScript "criomos-touched" ''
        # On a locked screen he is back only once he has unlocked it. The
        # desktop also says "touched" when the lock itself comes on.
        case "$(${pkgs.systemd}/bin/busctl get-property ${lib.escapeShellArgs cfg.lockedHint})" in
          "b true") exit 0 ;;
        esac
        exec ${tell}
      ''}";
      description = "Command for the desktop to run at the first touch after it was left.";
    };
    unlocked = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = tell;
      description = "Command for the desktop to run at the unlocking. It asks nothing: the hint may still say locked.";
    };
  };
  config = lib.mkIf (cfg.told != [ ]) {
    systemd.user.services.${cfg.unit} = {
      Unit = {
        Description = "He is back at the screen";
        After = [ cfg.login ];
      };
      Service = {
        Type = "oneshot";
        ExecStart = "${pkgs.systemd}/bin/systemctl --user --no-block try-reload-or-restart ${lib.escapeShellArgs cfg.told}";
      };
      Install.WantedBy = [ cfg.login ];
    };
  };
}
