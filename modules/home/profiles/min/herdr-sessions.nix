# A dedicated Herdr server for one named session, beside the declared
# herdr-server and touching none of it. It runs `herdr --session <name>
# server` under env -i with its isolated roots (isolated-roots.nix), except
# its configuration root: XDG_CONFIG_HOME is the session's own configRoot, a
# directory no other unit's XDG_CONFIG_HOME names. The stock Herdr places the
# named session's API socket at <configRoot>/herdr/sessions/<name>/herdr.sock,
# and the client socket beside it. A Flow Nexus that drives the session is
# given that root and that name as data in its typed Nexus configuration
# (HerdrConfigRoot, HerdrSessionName) and sets XDG_CONFIG_HOME to the root on
# its Herdr child commands only; its own environment names no Herdr root, so
# nothing finds the session by ambient discovery. No HERDR_SOCKET_PATH or
# HERDR_CLIENT_SOCKET_PATH reaches the server, and no default session stands
# behind it. An opted-in server restores the user session's optional
# XDG values at PTY spawn only; Herdr itself still uses these control roots.
#
# The configuration root is an owned directory (owned-directories.nix),
# made by activation before any unit starts, and declared besides as a
# systemd user tmpfiles rule in its own file under ~/.config/user-tmpfiles.d,
# as the isolated roots are.
#
# The unit follows the declared herdr-server: Type=exec, no restart, kill of
# its control group, in app.slice. The handover guard of herdr.nix matches
# only a bare `herdr server`, so this server never trips it.
{
  config,
  lib,
  pkgs,
  user,
  ...
}:
let
  cfg = config.criomosHome.herdrSessions;
  rootSets = config.criomosHome.isolatedRoots;
  sizeAtLeast = (import ../../../../lib/horizon-user.nix { inherit lib; }).sizeAtLeast user.size;
  isolatedCommand = import ../../../../lib/isolated-command.nix { inherit lib pkgs; };
  absolute = lib.types.strMatching "/.+";
  session =
    { name, config, ... }:
    {
      options = {
        package = lib.mkOption {
          type = lib.types.package;
          description = "The Herdr client its Flow Nexus finds on PATH; by default also the server.";
        };
        serverPackage = lib.mkOption {
          type = lib.types.package;
          default = config.package;
          description = "Wire-compatible Herdr server package, when the server needs a pane-only patch.";
        };
        paneSessionXdg = lib.mkEnableOption "preserving optional user-manager XDG values in the server's PTY children";
        roots = lib.mkOption {
          type = lib.types.str;
          description = "The isolated root set (criomosHome.isolatedRoots) whose HOME, state and runtime roots and PATH the server runs under, from the Flow Nexus driving it.";
        };
        configRoot = lib.mkOption {
          type = absolute;
          description = "The server's XDG_CONFIG_HOME, where its session's sockets lie: the HerdrConfigRoot of the Flow Nexus driving it, and no root set's configuration home.";
        };
        unit = lib.mkOption {
          type = lib.types.str;
          readOnly = true;
          default = "herdr-${name}";
          description = "The server's unit.";
        };
        socket = lib.mkOption {
          type = lib.types.str;
          readOnly = true;
          default = "${config.configRoot}/herdr/sessions/${name}/herdr.sock";
          description = "The session's API socket, where the stock Herdr places it.";
        };
      };
    };
in
{
  imports = [ ./owned-directories.nix ];

  options.criomosHome.herdrSessions = lib.mkOption {
    type = lib.types.attrsOf (lib.types.submodule session);
    default = { };
    description = "Dedicated Herdr servers, one per named session.";
  };

  config = lib.mkIf (sizeAtLeast "Min" && cfg != { }) {
    assertions = lib.concatLists (
      lib.mapAttrsToList (name: server: [
        {
          assertion =
            builtins.match "[A-Za-z0-9._-]+" name != null && name != "default" && name != "." && name != "..";
          message = "criomosHome.herdrSessions.${name}: a session is named by ASCII letters, digits, '.', '_' and '-', and is not the default session.";
        }
        {
          assertion = rootSets ? ${server.roots};
          message = "criomosHome.herdrSessions.${name}.roots ${server.roots} is not one of criomosHome.isolatedRoots.";
        }
        {
          assertion = lib.all (set: set.configHome != server.configRoot) (lib.attrValues rootSets);
          message = "criomosHome.herdrSessions.${name}.configRoot ${server.configRoot} is an isolated root set's configuration home; a session's root is its own.";
        }
      ]) cfg
    );

    criomosHome.ownedDirectories.absolute = map (server: server.configRoot) (lib.attrValues cfg);
    xdg.configFile = lib.mapAttrs' (
      name: server:
      lib.nameValuePair "user-tmpfiles.d/herdr-session-${name}.conf" {
        text = "d ${server.configRoot} 0700 - - -\n";
      }
    ) cfg;

    systemd.user.services = lib.mapAttrs' (
      name: server:
      let
        roots = rootSets.${server.roots};
      in
      lib.nameValuePair server.unit {
        Unit = {
          Description = "Herdr server, session ${name}";
          After = [ "systemd-tmpfiles-setup.service" ];
        };
        Service = {
          Type = "exec";
          WorkingDirectory = roots.workingDirectory;
          ExecStart = isolatedCommand {
            variables =
              roots.environment
              // {
                XDG_CONFIG_HOME = server.configRoot;
              }
              // lib.optionalAttrs server.paneSessionXdg { HERDR_PANE_SESSION_XDG = "1"; };
            passed = roots.passed;
            retainAs = lib.optionalAttrs server.paneSessionXdg {
              XDG_CONFIG_HOME = "HERDR_PANE_XDG_CONFIG_HOME";
              XDG_RUNTIME_DIR = "HERDR_PANE_XDG_RUNTIME_DIR";
              XDG_STATE_HOME = "HERDR_PANE_XDG_STATE_HOME";
            };
            argv = [
              "${server.serverPackage}/bin/herdr"
              "--session"
              name
              "server"
            ];
          };
          Restart = "no";
          KillMode = "control-group";
          Slice = "app.slice";
        };
        Install.WantedBy = [ "default.target" ];
      }
    ) cfg;
  };
}
