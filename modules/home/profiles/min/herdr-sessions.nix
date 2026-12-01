# A dedicated Herdr server for one named session, beside the declared
# herdr-server and touching none of it. It runs `herdr --session <name>
# server` under its isolated roots (isolated-roots.nix), alone: the stock
# Herdr places the named session's API socket at
# $XDG_CONFIG_HOME/herdr/sessions/<name>/herdr.sock, and the client socket
# beside it, so the Flow Nexus that drives the session names the same roots
# and finds it by `herdr --session <name>` and `herdr session list --json`.
# No HERDR_SOCKET_PATH or HERDR_CLIENT_SOCKET_PATH reaches it, and no default
# session stands behind it.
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
  session =
    { name, config, ... }:
    {
      options = {
        package = lib.mkOption {
          type = lib.types.package;
          description = "The Herdr whose bin/herdr serves the session, and which its Flow Nexus finds first on PATH.";
        };
        roots = lib.mkOption {
          type = lib.types.str;
          description = "The isolated root set (criomosHome.isolatedRoots) the server runs under: the one the Flow Nexus driving it names, so both read one XDG_CONFIG_HOME.";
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
          default = "${rootSets.${config.roots}.configHome}/herdr/sessions/${name}/herdr.sock";
          description = "The session's API socket, where the stock Herdr places it.";
        };
      };
    };
in
{
  options.criomosHome.herdrSessions = lib.mkOption {
    type = lib.types.attrsOf (lib.types.submodule session);
    default = { };
    description = "Dedicated Herdr servers, one per named session.";
  };

  config = lib.mkIf (sizeAtLeast "Min" && cfg != { }) {
    assertions = lib.concatLists (
      lib.mapAttrsToList (name: server: [
        {
          assertion = builtins.match "[A-Za-z0-9._-]+" name != null && name != "default" && name != "." && name != "..";
          message = "criomosHome.herdrSessions.${name}: a session is named by ASCII letters, digits, '.', '_' and '-', and is not the default session.";
        }
        {
          assertion = rootSets ? ${server.roots};
          message = "criomosHome.herdrSessions.${name}.roots ${server.roots} is not one of criomosHome.isolatedRoots.";
        }
      ]) cfg
    );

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
          WorkingDirectory = roots.home;
          ExecStart = isolatedCommand {
            variables = roots.environment;
            argv = [
              "${server.package}/bin/herdr"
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
