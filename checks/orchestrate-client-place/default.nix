{ inputs, pkgs, ... }:
let
  cfg = (import ../orchestrate-fixture.nix { inherit inputs pkgs; }).config;
  orch = cfg.criomosHome.orchestrate;
  clients = orch.clients;
  place = cfg.xdg.configFile."nexus/orchestrate.datom";
in
assert place.text == "{ ${orch.place} }\n";
assert builtins.elem orch.lockSnapshot cfg.home.packages;
pkgs.runCommand "orchestrate-client-place" { } ''
  set -eu
  export HOME="$TMPDIR/home"
  export XDG_CONFIG_HOME="$HOME/.config"
  export XDG_RUNTIME_DIR="$TMPDIR/run"
  export ORCHESTRATE_SOCKET="$TMPDIR/legacy-ordinary.sock"
  export ORCHESTRATE_META_SOCKET="$TMPDIR/legacy-meta.sock"
  mkdir -p "$XDG_CONFIG_HOME" "$XDG_RUNTIME_DIR"
  test "$(readlink ${clients}/bin/orchestrate)" = "${orch.translatorPackage}/bin/orchestrate"
  test "$(readlink ${clients}/bin/orchestrate-meta)" = "${orch.translatorPackage}/bin/orchestrate-meta"
  test ! -e "${clients}/bin/meta-orchestrate"
  test ! -e "${clients}/bin/orchestrate-daemon"
  missing() {
    if timeout 2s "$1" "$2" > "$TMPDIR/reply" 2> "$TMPDIR/refusal"; then
      exit 1
    else
      test "$?" -eq 2
    fi
    test ! -s "$TMPDIR/reply"
    grep -F "$XDG_CONFIG_HOME/nexus/orchestrate.datom" "$TMPDIR/refusal"
  }
  missing ${clients}/bin/orchestrate Observe
  missing ${clients}/bin/orchestrate-meta Read
  touch "$out"
''
