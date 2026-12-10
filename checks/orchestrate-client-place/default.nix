{ inputs, pkgs, ... }:
let
  cfg = (import ../../fixtures/orchestrate.nix { inherit inputs pkgs; }).config;
  orch = cfg.criomosHome.orchestrate;
  clients = orch.clients;
  place = cfg.xdg.configFile."nexus/orchestrate.datom";
in
assert place.text == "{ ${orch.place} }\n";
assert orch.clientConfigHome == cfg.xdg.configHome;
assert builtins.elem orch.lockSnapshot cfg.home.packages;
pkgs.runCommand "orchestrate-client-place" { } ''
  set -eu
  export HOME="$TMPDIR/home"
  export XDG_RUNTIME_DIR="$TMPDIR/run"
  export ORCHESTRATE_SOCKET="$TMPDIR/legacy-ordinary.sock"
  export ORCHESTRATE_META_SOCKET="$TMPDIR/legacy-meta.sock"
  mkdir -p "$XDG_RUNTIME_DIR"
  test -x "${clients}/bin/orchestrate"
  test -x "${clients}/bin/orchestrate-meta"
  test ! -e "${clients}/bin/meta-orchestrate"
  test ! -e "${clients}/bin/orchestrate-daemon"
  missing() {
    if timeout 2s "$1" "$2" > "$TMPDIR/reply" 2> "$TMPDIR/refusal"; then
      exit 1
    else
      test "$?" -eq 2
    fi
    test ! -s "$TMPDIR/reply"
    grep -F "${orch.clientConfigHome}/nexus/orchestrate.datom" "$TMPDIR/refusal"
    if grep -F "$XDG_CONFIG_HOME" "$TMPDIR/refusal"; then exit 1; fi
  }
  for shell in herdr-v0670 nexus-v0810; do
    export XDG_CONFIG_HOME="$TMPDIR/$shell"
    export XDG_RUNTIME_DIR="$TMPDIR/$shell/runtime"
    mkdir -p "$XDG_CONFIG_HOME/nexus"
    printf '%s\n' '{ unrelated-place }' >"$XDG_CONFIG_HOME/nexus/orchestrate.datom"
    missing ${clients}/bin/orchestrate Observe
    missing ${clients}/bin/orchestrate-meta Read
  done
  touch "$out"
''
