# Isolated roots: a named set of the roots a group of units runs under,
# alone. Each set holds HOME, XDG_CONFIG_HOME, XDG_STATE_HOME,
# XDG_RUNTIME_DIR and PATH, every one declared; a unit run under it
# (lib/isolated-command.nix) sees these and nothing of the user manager's
# environment, so no inherited root, socket override or PATH entry reaches
# it. A Flow Nexus and the Herdr server it drives name the same set, so its
# panes share the Nexus's HOME, state and runtime roots and PATH; the server
# alone replaces XDG_CONFIG_HOME by its own configuration root
# (herdr-sessions.nix), which the Nexus is given as data, never as a root.
#
# The runtime root is named under the user's runtime directory (%t), since
# no declaration holds the uid. The set's four directories are declared as
# systemd user tmpfiles rules in their own file under
# ~/.config/user-tmpfiles.d, as nexus-places.nix declares the shared places:
# the host's systemd-tmpfiles-setup.service makes them at every start of the
# user manager, and activation applies the file when it changes.
{
  config,
  lib,
  pkgs,
  user,
  ...
}:
let
  cfg = config.criomosHome.isolatedRoots;
  sizeAtLeast = (import ../../../../lib/horizon-user.nix { inherit lib; }).sizeAtLeast user.size;
  absolute = lib.types.strMatching "/.+";
  underRuntime = lib.types.strMatching "[^/].*";
  directory = path: "d ${path} 0700 - - -";
  roots =
    { config, ... }:
    {
      options = {
        home = lib.mkOption {
          type = absolute;
          description = "HOME.";
        };
        configHome = lib.mkOption {
          type = absolute;
          description = "XDG_CONFIG_HOME.";
        };
        stateHome = lib.mkOption {
          type = absolute;
          description = "XDG_STATE_HOME.";
        };
        runtimeHome = lib.mkOption {
          type = underRuntime;
          description = "XDG_RUNTIME_DIR, as a path under the user's runtime directory.";
        };
        path = lib.mkOption {
          type = lib.types.listOf absolute;
          description = "PATH, in order.";
        };
        variables = lib.mkOption {
          type = lib.types.attrsOf lib.types.str;
          default = { };
          description = "Further variables, each named: CLAUDE_CONFIG_DIR where harness state is wanted elsewhere than HOME/.claude.";
        };
        environment = lib.mkOption {
          type = lib.types.attrsOf lib.types.str;
          readOnly = true;
          default = {
            HOME = config.home;
            XDG_CONFIG_HOME = config.configHome;
            XDG_STATE_HOME = config.stateHome;
            XDG_RUNTIME_DIR = "%t/${config.runtimeHome}";
            PATH = lib.concatStringsSep ":" config.path;
          }
          // config.variables;
          description = "The whole environment of a unit run under these roots, as systemd renders it: %t is the user's runtime directory.";
        };
      };
    };
in
{
  options.criomosHome.isolatedRoots = lib.mkOption {
    type = lib.types.attrsOf (lib.types.submodule roots);
    default = { };
    description = "Named sets of isolated roots; each is its units' whole environment.";
  };

  config = lib.mkIf (sizeAtLeast "Min" && cfg != { }) {
    xdg.configFile = lib.mapAttrs' (
      name: set:
      let
        file = "user-tmpfiles.d/isolated-roots-${name}.conf";
      in
      lib.nameValuePair file {
        text = lib.concatMapStrings (path: directory path + "\n") [
          set.home
          set.configHome
          set.stateHome
          "%t/${set.runtimeHome}"
        ];
        onChange = ''
          run env XDG_RUNTIME_DIR="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}" \
            ${pkgs.systemd}/bin/systemd-tmpfiles --user --create "${config.xdg.configHome}/${file}"
        '';
      }
    ) cfg;
  };
}
