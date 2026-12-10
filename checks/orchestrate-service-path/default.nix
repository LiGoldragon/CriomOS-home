{ inputs, pkgs, ... }:
let
  cfg = (import ../../fixtures/orchestrate.nix { inherit inputs pkgs; }).config;
  orch = cfg.criomosHome.orchestrate;
  unit = cfg.systemd.user.services.orchestrate-nexus;
  svc = unit.Service;
  prep = pkgs.lib.toList svc.ExecStartPre;
  start = pkgs.lib.toList svc.ExecStart;
  client = "${orch.clients}/bin/orchestrate";
  meta = "${orch.clients}/bin/orchestrate-meta";
  placeFile = cfg.xdg.configFile."nexus/orchestrate.datom".source;
in
assert svc.StateDirectory == orch.stateDirectory;
assert svc.RuntimeDirectory == "nexus/${orch.place}";
assert svc.RuntimeDirectoryMode == "0700" && svc.StateDirectoryMode == "0700";
assert svc.RuntimeDirectoryPreserve == "no" && svc.Restart == "on-failure";
assert builtins.length prep == 1 && builtins.length start == 1;
assert unit.Install.WantedBy == [ "default.target" ];
assert builtins.elem orch.clients cfg.home.packages;
pkgs.runCommand "orchestrate-matched-service-path" { } ''
  set -eu
  umask 077
  export HOME=${pkgs.lib.escapeShellArg cfg.home.homeDirectory}
  binding=${pkgs.lib.escapeShellArg orch.clientConfigHome}
  export XDG_CONFIG_HOME="$TMPDIR/caller"
  export XDG_RUNTIME_DIR=${pkgs.lib.escapeShellArg orch.clientRuntimeDirectory}
  export XDG_STATE_HOME="$HOME/.local/state"
  export RUNTIME_DIRECTORY="$XDG_RUNTIME_DIR/${svc.RuntimeDirectory}"
  export STATE_DIRECTORY="$XDG_STATE_HOME/${svc.StateDirectory}"
  export ORCHESTRATE_SOCKET="$TMPDIR/retired.sock"
  export ORCHESTRATE_META_SOCKET="$TMPDIR/retired-meta.sock"
  mkdir -p "$RUNTIME_DIRECTORY" "$STATE_DIRECTORY" "$binding/nexus"
  install -m 0600 ${placeFile} "$binding/nexus/orchestrate.datom"
  ${builtins.head prep}
  ${builtins.head start} >"$TMPDIR/pair.log" 2>&1 &
  pair=$!
  trap 'kill "$pair" 2>/dev/null || :; wait "$pair" 2>/dev/null || :' EXIT
  for attempt in $(seq 1 100); do
    if test -S "$RUNTIME_DIRECTORY/orchestrate-translator.sock" &&
       test -S "$RUNTIME_DIRECTORY/orchestrate-meta-translator.sock"; then
      break
    fi
    kill -0 "$pair" 2>/dev/null || { cat "$TMPDIR/pair.log" >&2; exit 1; }
    sleep .05
  done
  ordinary() { timeout 2s ${client} "$1"; }
  admin() { timeout 2s ${meta} "$1" | tr '\n' ' ' | xargs; }

  test "$(ordinary Observe)" = 'Observed.[]'
  test "$(admin Read)" = 'Current.{ 100000 64 }'
  for shell in herdr-v0670 nexus-v0810; do
    export XDG_CONFIG_HOME="$TMPDIR/$shell"
    export XDG_RUNTIME_DIR="$TMPDIR/$shell/runtime"
    mkdir -p "$XDG_CONFIG_HOME/nexus"
    printf '%s\n' '{ unrelated-place }' >"$XDG_CONFIG_HOME/nexus/orchestrate.datom"
    test "$(ordinary Observe)" = 'Observed.[]'
    test "$(admin Read)" = 'Current.{ 100000 64 }'
    test "$(timeout 2s ${orch.lockSnapshot}/bin/orchestrate-locks)" = '[]'
  done
  test -s "$STATE_DIRECTORY/orchestrate.matrix"
  test ! -e "$ORCHESTRATE_SOCKET"
  test ! -e "$ORCHESTRATE_META_SOCKET"
  test "$(ordinary 'Lock.{ Review original [ «/fixture/with space» ] «review  fixture» }')" =     'Locked.{ 1 Review original [ «/fixture/with space» ] «review  fixture» }'
  test "$(ordinary 'Give.{ 1 successor }')" =     'Given.{ 1 Review successor [ «/fixture/with space» ] «review  fixture» }'
  test "$(ordinary 'Lock.{ Conflicting competitor [ «/fixture/with space/child» ] child }')" =     'Overlapped.{ 1 Review successor [ «/fixture/with space» ] «review  fixture» }'
  test "$(ordinary Observe)" = 'Observed.[ { 1 Review successor [ «/fixture/with space» ] «review  fixture» } ]'
  test "$(ordinary 'ReleaseAll.successor')" = 'ReleasedAll.[ { 1 Review successor [ «/fixture/with space» ] «review  fixture» } ]'
  test "$(ordinary 'Release.1')" = 'Unknown.1'
  test "$(ordinary Observe)" = 'Observed.[]'
  touch "$out"
''
