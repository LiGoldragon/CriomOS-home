# Owned directories: the exact directories a group of isolated units runs in
# (isolated-roots.nix, herdr-sessions.nix, curriculum-instances.nix), made by
# Home and owned by the user, mode 0700. Each module that declares such a
# directory lists it here, and declares it besides as a systemd user tmpfiles
# rule in its own file under ~/.config/user-tmpfiles.d, written parent-first.
#
# Two paths make them, and activation never runs systemd-tmpfiles:
# - At a switch, the activation step below makes them, before any unit is
#   started (before reloadSystemd) and before the place file is written
#   (flow-nexus-place.nix orders an isolated version's place step after it).
#   A Lojix activation runs inside a transient `systemd-run --user` unit with
#   PrivateTmp=yes, so in its user namespace /run/user is owned by nobody,
#   and systemd-tmpfiles refuses every rule under /run/user/<uid> as an
#   unsafe path transition; its safety checks stay as they are and it is not
#   run there. The step makes the directories itself, parent-first (a parent
#   sorts before every path under it), and for each path checks that its
#   parent is a directory owned by the user and not a symbolic link; it makes
#   the path, mode 0700, only when nothing stands there, and fails when
#   anything but a directory owned by the user stands there. It follows no
#   symbolic link and writes to no existing directory but by making the one
#   listed path in it. Shared runtime parents such as nexus and its places
#   are listed by nexus-places.nix, from the same declaration as tmpfiles.
#   The runtime root is /run/user/$(id -u), since a Lojix activation runs
#   without XDG_RUNTIME_DIR. Before first login it does not exist yet:
#   activation handles persistent paths and the user manager makes the
#   runtime paths when it starts.
# - At every start of the user manager, the host's systemd-tmpfiles-setup
#   user service applies the tmpfiles rules. Directories under /run/user
#   vanish at reboot, and that service runs in the user manager itself, with
#   no PrivateTmp or user namespace, where /run/user is owned by root, so the
#   transition to /run/user/<uid> is safe; the units that use them are
#   ordered after it.
#
# Nothing here is evaluated unless a module that declares owned directories
# is imported.
{
  config,
  lib,
  ...
}:
let
  cfg = config.criomosHome.ownedDirectories;
  runtime = import ../../../../lib/user-runtime-activation.nix;
  absolute = lib.types.strMatching "/.+";
  underRuntime = lib.types.strMatching "[^/].*";
  # Parent-first: a path sorts after every proper prefix of it.
  parentFirst = paths: lib.sort lib.lessThan (lib.unique paths);
  ownedDirectory = path: "ownedDirectory ${path}\n";
in
{
  options.criomosHome.ownedDirectories = {
    absolute = lib.mkOption {
      type = lib.types.listOf absolute;
      default = [ ];
      description = "Owned directories by absolute path.";
    };
    runtime = lib.mkOption {
      type = lib.types.listOf underRuntime;
      default = [ ];
      description = "Owned directories under the user's runtime directory, /run/user/<uid>, as paths relative to it.";
    };
    step = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = "ownedDirectories";
      description = "The activation step that makes them; a step that writes into them is ordered after it.";
    };
  };

  config = lib.mkIf (cfg.absolute != [ ] || cfg.runtime != [ ]) {
    home.activation.${cfg.step} = lib.hm.dag.entryBetween [ "reloadSystemd" ] [ "writeBoundary" ] (
      ''
        ${runtime.root}
        declare -A ownedDirectoryPlanned=()
        ownedDirectory() {
          local path=$1
          local parent=''${1%/*}
          if [[ ! -v ownedDirectoryPlanned[$parent] ]] \
            && [[ -L $parent || ! -d $parent || ! -O $parent ]]; then
            errorEcho "ownedDirectories: $parent, the parent of $path, is not a directory owned by uid $(id -u), or is a symbolic link"
            exit 1
          fi
          if [[ -L $path ]]; then
            errorEcho "ownedDirectories: $path is a symbolic link"
            exit 1
          elif [[ ! -e $path ]]; then
            run mkdir -m 0700 -- "$path"
            if [[ -v DRY_RUN ]]; then
              ownedDirectoryPlanned[$path]=1
            fi
          elif [[ ! -d $path || ! -O $path ]]; then
            errorEcho "ownedDirectories: $path is not a directory owned by uid $(id -u)"
            exit 1
          fi
        }
      ''
      + lib.concatMapStrings (path: ownedDirectory (lib.escapeShellArg path)) (parentFirst cfg.absolute)
      + lib.optionalString (cfg.runtime != [ ]) (runtime.whenAvailable (
        lib.concatMapStrings (path: ownedDirectory ''"$runtimeRoot"/${lib.escapeShellArg path}'') (
          parentFirst cfg.runtime
        )
      ))
      + ''
        unset -f ownedDirectory
        unset ownedDirectoryPlanned runtimeRoot
      ''
    );
  };
}
