#!/usr/bin/env bash
# run-fixtures.bash FUNCTIONS HOME_MANAGER_SH FIXTURES BASH
#
# Runs the activation's own reload functions (FUNCTIONS is the text
# modules/home/profiles/min/herdr-sessions.nix sources, not a copy) against a
# stub herdr (interpreted by the absolute BASH given: a sandbox has no
# /usr/bin/env) that prints a fixture's stdout and stderr and exits with its rc.
# Home Manager's own run, errorEcho and verboseEcho come from HOME_MANAGER_SH.
# Each case runs in a bash with the activation script's options
# (set -eu -o pipefail), as the activation does.
#
# A fixture <case>/ holds rc, stdout, stderr and expect, whose lines are
#   word=<applied|partial|failed|refused|malformed|absent>  the status word
#   marker=<present|absent|skip>  the not-loaded marker afterwards
#   exit=<0|1>                    the exit status of the apply function
#   stale=1                       a stale marker exists before
#   unwritable=1                  the marker's directory cannot be made
#   undeletable=1                 the stale marker cannot be removed
set -u
functions="$1"
homeManager="$2"
fixtures="$3"
stubBash="$4"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
failures=0
cases=0

fail() {
  echo "FAIL $case: $*"
  failures=$((failures + 1))
}

want() { grep -m1 "^$1=" "$fixtures/$case/expect" | cut -d= -f2-; }
has() { grep -q "^$1=1\$" "$fixtures/$case/expect"; }

for dir in "$fixtures"/*/; do
  case="$(basename "$dir")"
  cases=$((cases + 1))
  work="$scratch/$case"
  mkdir -p "$work/root"
  stub="$work/herdr"
  cat > "$stub" <<STUB
#!$stubBash
cat "$dir/stdout"
cat "$dir/stderr" >&2
exit "\$(cat "$dir/rc")"
STUB
  chmod +x "$stub"
  marker="$work/state/config-not-loaded"
  if has unwritable; then
    : > "$work/state"
  elif has stale; then
    mkdir -p "$work/state"
    if has undeletable; then
      mkdir -p "$marker"
      : > "$marker/held"
    else
      echo stale > "$marker"
    fi
  fi

  # The status word, from the function alone.
  word="$(
    set -eu -o pipefail
    source "$homeManager"
    source "$functions"
    herdrSessionReloadStatus "$(cat "$dir/rc")" "$(cat "$dir/stdout")" "$(cat "$dir/stderr")"
  )"
  case "${word%%:*}" in
    "$(want word)") ;;
    *) fail "status word is '$word', expected $(want word)" ;;
  esac

  # The whole apply path, in the activation's shell options.
  out="$work/out"
  # Not in a || list: that would switch the subshell's set -e off.
  (
    set -eu -o pipefail
    source "$homeManager"
    source "$functions"
    newGenPath=/nix/store/generation
    herdrSessionApplyReload v0670 "$work/root" "$stub" "$marker" invocation-1
    echo "REACHED-END"
  ) > "$out" 2>&1
  rc=$?
  expectExit="$(want exit)"
  if [ "$expectExit" = 0 ]; then
    [ "$rc" -eq 0 ] || fail "exit $rc, expected 0: $(cat "$out")"
    grep -q REACHED-END "$out" || fail "did not reach the end"
  else
    [ "$rc" -ne 0 ] || fail "exited 0, expected a failure"
    ! grep -q REACHED-END "$out" || fail "went on after a failure it must stop at"
  fi
  # "reloaded" is printed for an applied reply whose marker is cleared, and
  # for nothing else.
  if [ "$(want word)" = applied ] && [ "$expectExit" = 0 ]; then
    grep -q "Herdr session v0670: reloaded" "$out" || fail "applied but 'reloaded' not printed"
    ! grep -q 'was not applied' "$out" || fail "applied reported as not applied"
  else
    ! grep -q "Herdr session v0670: reloaded" "$out" || fail "'reloaded' printed for $(want word), exit $expectExit"
  fi
  if [ "$(want word)" != applied ] && [ "$expectExit" = 0 ]; then
    grep -q "the reload was not applied" "$out" || fail "not applied but not reported"
  fi
  if [ "$expectExit" != 0 ]; then
    grep -q "could not" "$out" || fail "a marker I/O failure is not reported"
  fi
  case "$(want marker)" in
    present)
      [ -f "$marker" ] || fail "no marker"
      grep -q '^generation=/nix/store/generation$' "$marker" || fail "marker lacks the generation"
      grep -q '^invocation=invocation-1$' "$marker" || fail "marker lacks the invocation"
      grep -q "^reason=reload not applied ($(want word)" "$marker" || fail "marker lacks the reason: $(cat "$marker")"
      ;;
    absent) [ ! -e "$marker" ] || fail "a marker remains" ;;
    skip) ;;
  esac
done

# The comparison of the generations' files, as the activation reads it.
(
  set -eu -o pipefail
  source "$homeManager"
  source "$functions"
  echo a > "$scratch/a"
  echo a > "$scratch/same"
  echo b > "$scratch/b"
  cases=$((cases + 1))
  [ "$(herdrSessionConfigurationChange "$scratch/a" "$scratch/same")" = unchanged ]
  [ "$(herdrSessionConfigurationChange "$scratch/a" "$scratch/b")" = changed ]
  [ "$(herdrSessionConfigurationChange "" "$scratch/b")" = changed ]
  [ "$(herdrSessionConfigurationChange "$scratch/none" "$scratch/b")" = changed ]
  [[ "$(herdrSessionConfigurationChange "$scratch/a" "$scratch/missing")" == error:* ]]
) || { echo "FAIL comparison of the generations' files"; failures=$((failures + 1)); }

echo "$cases cases, $failures failures"
[ "$failures" -eq 0 ]
