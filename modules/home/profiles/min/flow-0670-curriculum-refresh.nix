{
  lib,
  pkgs,
  checkouts,
}:
pkgs.writeShellScript "curriculum-refresh-v0670" (
  ''
    set -eu
    export PATH=${
      lib.makeBinPath [
        pkgs.coreutils
        pkgs.git
      ]
    }
    export GIT_SSL_CAINFO=${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt
    export GIT_TERMINAL_PROMPT=0

    refuse() {
      printf 'Curriculum context %s: %s\n' "$1" "$2" >&2
      exit 1
    }

    check_checkout() {
      local directory="$1" origin="$2" branch="$3"
      local actual_origin actual_head changes
      [[ -d "$directory/.git" && ! -L "$directory" && ! -L "$directory/.git" ]] ||
        refuse "$directory" 'not a managed checkout'
      actual_origin=$(git -C "$directory" remote get-url --all origin)
      [[ "$actual_origin" == "$origin" ]] ||
        refuse "$directory" 'unexpected origin'
      actual_head=$(git -C "$directory" symbolic-ref -q HEAD) ||
        refuse "$directory" 'HEAD is detached'
      [[ "$actual_head" == "refs/heads/$branch" ]] ||
        refuse "$directory" 'not on the configured branch'
      changes=$(git -C "$directory" status --porcelain --untracked-files=all --ignored=matching --ignore-submodules=none)
      [[ -z "$changes" ]] ||
        refuse "$directory" 'checkout is not clean'
    }

    refresh_checkout() {
      local directory="$1" origin="$2" branch="$3"
      local previous fetched
      if [[ ! -e "$directory" && ! -L "$directory" ]]; then
        mkdir -p -- "''${directory%/*}"
        git clone --quiet --no-tags --single-branch --branch "$branch" -- "$origin" "$directory"
        check_checkout "$directory" "$origin" "$branch"
        return
      fi
      check_checkout "$directory" "$origin" "$branch"
      previous=$(git -C "$directory" rev-parse --verify HEAD)
      # Use FETCH_HEAD, not clone's force-mapped remote-tracking ref.
      git -C "$directory" fetch --quiet --no-tags --refmap= origin "refs/heads/$branch"
      fetched=$(git -C "$directory" rev-parse --verify 'FETCH_HEAD^{commit}')
      if [[ "$previous" != "$fetched" ]]; then
        git -C "$directory" merge-base --is-ancestor "$previous" "$fetched" ||
          refuse "$directory" 'not a fast-forward of the configured branch'
        git -C "$directory" merge --quiet --ff-only --no-overwrite-ignore "$fetched"
      fi
    }
  ''
  + lib.concatMapStringsSep "\n" (
    checkout:
    "refresh_checkout ${
      lib.escapeShellArgs [
        checkout.directory
        checkout.origin
        checkout.branch
      ]
    }"
  ) (builtins.attrValues checkouts)
  + "\n"
)
