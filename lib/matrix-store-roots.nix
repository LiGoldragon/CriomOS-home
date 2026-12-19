# A Matrix outlives the Home generation that seeded or configured it, so
# each store path its state names is rooted from beside it, for as long as
# it names that path. The paths are found the way Nix finds any file's
# references: by their hashes in the file's bytes.
#
#   matrix-store-roots <roots-directory> <file>...
#
# The files are the instance's state: its Matrix, the seed it takes when it
# has none, a file of its configuration. One that does not exist names
# nothing. Afterwards the roots directory holds one indirect root for each
# store path the files name, and nothing else. What it cannot root it
# reports, and it never fails the unit that runs it.
{ lib, pkgs }:
pkgs.writeShellScript "matrix-store-roots" ''
  set -u
  export PATH=${
    lib.makeBinPath [
      pkgs.coreutils
      pkgs.gnugrep
      pkgs.nix
    ]
  }
  roots=$1
  shift
  mkdir -m 0700 -p -- "$roots"
  named=
  for prefix in $(grep -shaoE '${builtins.storeDir}/[0-9a-df-np-sv-z]{32}-' -- "$@" | sort -u); do
    for path in "$prefix"*; do
      case $path in
        *'*') echo "$prefix… is named in $*, but the store no longer holds it" >&2 ;;
        *.lock | *.chroot | *.check) ;;
        *)
          named="$named$path"$'\n'
          nix-store --add-root "$roots/''${path##*/}" --realise "$path" >/dev/null \
            || echo "cannot root $path, named in $*" >&2
          ;;
      esac
    done
  done
  for link in "$roots"/*; do
    [ -L "$link" ] || continue
    case $'\n'"$named" in
      *$'\n'"$(readlink -- "$link")"$'\n'*) ;;
      *) rm -f -- "$link" ;;
    esac
  done
  exit 0
''
