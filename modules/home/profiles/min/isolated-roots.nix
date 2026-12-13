# Isolated roots: a named set of the roots a group of units runs under,
# alone. Each set holds HOME, XDG_CONFIG_HOME, XDG_STATE_HOME,
# XDG_RUNTIME_DIR and PATH, every one declared; a unit run under it
# (lib/isolated-command.nix) sees these and nothing of the user manager's
# environment, so no inherited root, socket override or PATH entry reaches
# it. A Flow Nexus and the Herdr server it drives name the same set, so its
# panes share the Nexus's HOME, state and runtime roots and PATH; the server
# alone replaces XDG_CONFIG_HOME by its own configuration root
# for the default server, which the Nexus is given as data, never as an isolated root.
#
# The runtime root is named under the user's runtime directory (%t), since
# no declaration holds the uid. The set's four directories are owned
# directories (owned-directories.nix): activation makes them, parent-first,
# before any unit starts, and they are declared besides as systemd user
# tmpfiles rules, parent-first, in their own file under
# ~/.config/user-tmpfiles.d, which the host's systemd-tmpfiles-setup.service
# applies at every start of the user manager.
{
  config,
  lib,
  user,
  ...
}:
let
  cfg = config.criomosHome.isolatedRoots;
  sizeAtLeast = (import ../../../../lib/horizon-user.nix { inherit lib; }).sizeAtLeast user.size;
  absolute = lib.types.strMatching "/.+";
  underRuntime = lib.types.strMatching "[^/].*";
  directory = path: "d ${path} 0700 - - -";
  # Parent-first: a path sorts after every proper prefix of it.
  parentFirst = lib.sort lib.lessThan;
  # A set's three directories by absolute path; its runtime root lies under
  # the user's runtime directory.
  absoluteRoots = set: lib.optional (set.home != null) set.home ++ [
    set.configHome
    set.stateHome
  ];
  roots =
    { config, ... }:
    {
      options = {
        home = lib.mkOption {
          type = lib.types.nullOr absolute;
          description = "HOME, a directory of this set, made and kept by it; null passes the user manager's own HOME through unchanged, and the set never creates or chooses it.";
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
        passed = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          readOnly = true;
          default = lib.optional (config.home == null) "HOME";
          description = "Variables a unit under these roots passes through from the user manager unchanged.";
        };
        workingDirectory = lib.mkOption {
          type = lib.types.str;
          readOnly = true;
          default = if config.home == null then "%h" else config.home;
          description = "The working directory of a unit under these roots: HOME, or the user's home (%h) where HOME is passed through.";
        };
        environment = lib.mkOption {
          type = lib.types.attrsOf lib.types.str;
          readOnly = true;
          default = lib.optionalAttrs (config.home != null) {
            HOME = config.home;
          } // {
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
  imports = [ ./owned-directories.nix ];

  options.criomosHome.isolatedRoots = lib.mkOption {
    type = lib.types.attrsOf (lib.types.submodule roots);
    default = { };
    description = "Named sets of isolated roots; each is its units' whole environment.";
  };

  config = lib.mkIf (sizeAtLeast "Min" && cfg != { }) {
    criomosHome.ownedDirectories = {
      absolute = lib.concatMap absoluteRoots (lib.attrValues cfg);
      runtime = map (set: set.runtimeHome) (lib.attrValues cfg);
    };
    xdg.configFile = lib.mapAttrs' (
      name: set:
      lib.nameValuePair "user-tmpfiles.d/isolated-roots-${name}.conf" {
        text = lib.concatMapStrings (path: directory path + "\n") (
          parentFirst (absoluteRoots set) ++ [ "%t/${set.runtimeHome}" ]
        );
      }
    ) cfg;
  };
}
