# A Matrix outlives the Home generation that seeded it, so each store path
# it names is rooted from beside it, for as long as it names that path.
# The paths are found the way Nix finds any file's references: by their
# hashes in the file's bytes.
#
#   matrix-store-roots <roots-directory> <file>...
#
# The first of the files that exists is what the instance runs on: its
# Matrix, or the seed it takes when it has none. Afterwards the roots
# directory holds one indirect root for each store path that file names,
# and nothing else. What it cannot root it reports, and it never fails the
# unit that runs it.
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
  source=
  for candidate in "$@"; do
    if [ -e "$candidate" ]; then
      source=$candidate
      break
    fi
  done
  [ -n "$source" ] || exit 0
  mkdir -m 0700 -p -- "$roots"
  named=
  for prefix in $(grep -aoE '${builtins.storeDir}/[0-9a-df-np-sv-z]{32}-' -- "$source" | sort -u); do
    for path in "$prefix"*; do
      case $path in
        *'*') echo "$source names $prefix…, which the store no longer holds" >&2 ;;
        *.lock | *.chroot | *.check) ;;
        *)
          named="$named$path"$'\n'
          nix-store --add-root "$roots/''${path##*/}" --realise "$path" >/dev/null \
            || echo "cannot root $path, named by $source" >&2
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
