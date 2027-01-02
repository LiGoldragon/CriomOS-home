{ inputs, pkgs, ... }:
let
  inherit (pkgs) lib;
  notify = pkgs.writeShellScriptBin "notify-send" ''
    printf '%s\n' "$@" >> "$HOME/listener-notice"
  '';
  clients = import ../../modules/home/profiles/min/listener-clients.nix { inherit inputs pkgs; };
  profile =
    edge: size:
    import ../../modules/home/profiles/min/dictation.nix {
      inherit inputs lib;
      pkgs = pkgs // {
        libnotify = notify;
      };
      config.lib.niri.actions.spawn = executable: request: {
        command = [
          executable
          request
        ];
      };
      config.programs.niri.settings.input.keyboard.xkb.layout = "us";
      horizon.node.behavesAs.edge = edge;
      user.size = size;
    };
  module = (profile true "Min").content;
  binds = module.programs.niri.settings.binds;
  listenerUnit = module.systemd.user.services.listener;
  unit = listenerUnit.Service;
  configuration = lib.mapAttrsToList (path: file: ''
    cp ${pkgs.writeText (baseNameOf path) file.text} "$XDG_CONFIG_HOME/${path}"
  '') module.xdg.configFile;
  listenerVersion =
    (builtins.fromTOML (builtins.readFile "${inputs.listener}/Cargo.toml")).workspace.package.version;
  ordinary = "${clients.ordinary}/bin/listener";
  meta = "${clients.meta}/bin/listener-meta";
  assertion = lib.assertMsg;
in
assert assertion (
  (profile true "Min").condition
  && !(profile true "Zero").condition
  && !(profile false "Max").condition
) "Listener must keep the edge / minimum Home gate";
assert assertion (
  builtins.attrNames binds == [
    "Mod+Alt+V"
    "Mod+C"
    "Mod+V"
    "Mod+Z"
  ]
  &&
    binds."Mod+C".action.command == [
      ordinary
      "Begin"
    ]
  &&
    binds."Mod+V".action.command == [
      ordinary
      "End"
    ]
  &&
    binds."Mod+Z".action.command == [
      ordinary
      "Cancel"
    ]
  &&
    binds."Mod+Alt+V".action.command == [
      ordinary
      "Recall"
    ]
  && lib.all (binding: binding.repeat == false) (builtins.attrValues binds)
) "Listener must bind exactly the four proposal keys without repeat";
assert assertion (
  unit.UMask == "0077"
  && unit.StandardError == "journal"
  && lib.all (v: lib.elem v unit.PassEnvironment) [
    "WAYLAND_DISPLAY"
    "XDG_RUNTIME_DIR"
    "NIRI_SOCKET"
    "DBUS_SESSION_BUS_ADDRESS"
  ]
) "Listener must preserve session environment and journal Translator stderr";
assert assertion
  (!(unit ? EnvironmentFile) && listenerVersion == "5.3.5" && unit.RestartPreventExitStatus == [ 78 ])
  "Listener must serve the exact matched pair without the legacy environment file and must not loop on a truncated store";
assert assertion (
  listenerUnit.Unit.X-SwitchMethod == "keep-old"
) "The Home planner must keep the running Listener on declaration changes";
pkgs.runCommand "listener-dictation-bindings" { } ''
  set -eEu -o pipefail
  umask 077
  export HOME="$TMPDIR/home"
  export XDG_RUNTIME_DIR="$TMPDIR/runtime"
  export XDG_CONFIG_HOME="$TMPDIR/config"
  export XDG_STATE_HOME="$TMPDIR/state with space"
  mkdir -p "$HOME" "$XDG_RUNTIME_DIR" "$XDG_CONFIG_HOME/nexus"
  ${lib.concatStrings configuration}

  stop_pair() {
    if [[ -n "''${pair_pid:-}" ]]; then
      kill "$pair_pid" 2>/dev/null || true
      wait "$pair_pid" || true
      pair_pid=
    fi
  }
  trap stop_pair EXIT
  trap 'printf "Listener check failed at line %s\n" "$LINENO" >&2; cat pair.log >&2' ERR

  start_pair() {
    ${unit.ExecStart} > pair.log 2>&1 &
    pair_pid=$!
    for attempt in {1..100}; do
      if [[ "$(timeout 2 ${ordinary} Jobs 2>/dev/null)" == 'JobsListed.[]' ]] \
        && [[ -S "$XDG_STATE_HOME/nexus/listener/nexus-meta" ]]; then
        return
      fi
      kill -0 "$pair_pid" 2>/dev/null || break
      sleep 0.1
    done
    cat pair.log >&2
    exit 1
  }

  start_pair
  place="$XDG_STATE_HOME/nexus/listener"
  matrix="$place/listener.matrix"
  test -s "$matrix"
  test -d "$place/audio"
  test "$(stat -c '%a' "$place/audio")" = 700
  test -s "$place/programs.signal"
  # `set -e` lets a negated command pass; an unwanted thing has to end the check itself.
  if [[ -e "$XDG_RUNTIME_DIR/nexus/listener" || -e "$XDG_CONFIG_HOME/nexus/listener-words.datom" ]]; then
    exit 1
  fi
  cmp "$place/words.datom" ${inputs.listener}/crates/listener-emission/words.datom
  for cause in EmptyPiece RepeatedPhrase DiskSlow ListenerStopped NoMicrophone StartDeadline; do
    grep -q "$cause" "$place/words.datom"
  done

  flat() { tr '\n' ' ' | tr -s ' '; }
  created="$(timeout 5 ${meta} Configuration | flat)"
  [[ "$created" == Configuration.* ]]
  [[ "$created" == *'[ realtime-gpt-transcribe openai-file ] Pasted Copied AsRecorded'* ]]
  [[ "$created" == *'realtime OpenAiRealtimeTranscription.{ 24000 100 } wss://api.openai.com/v1/realtime?intent=transcription gpt-live-transcribe openai/api-key en '* ]]
  [[ "$created" == *'realtime-gpt-transcribe OpenAiRealtimeTranscription.{ 24000 100 } wss://api.openai.com/v1/realtime?intent=transcription gpt-transcribe openai/api-key en '* ]]
  [[ "$created" == *'openai-file OpenAiTranscription https://api.openai.com gpt-transcribe openai/api-key '* ]]
  [[ "$created" == *'[ Mentci Criome CriomOS Lojix Psyche psychic Soma edition Criad ]'* ]]
  [[ "$created" == *"$place/audio"*' 60 2 5 { Default Listener 48000 Mono'* ]]
  [[ "$created" == *'SyncEachPage Interrupt 50 }'* ]]

  # The same clients that drive the four bindings and both widget streams
  # speak the running contract, without starting recording or reaching a provider.
  [[ "$(timeout 5 ${ordinary} End)" == 'Ended.Unchanged' ]]
  [[ "$(timeout 5 ${ordinary} Cancel)" == 'Refused.NothingRecording' ]]
  [[ "$(timeout 5 ${ordinary} Recall)" == Refused.NothingKept ]]
  [[ "$(timeout 5 ${meta} 'Configure.Order.[ absent-fixture ]')" == 'Configured.Order.[ absent-fixture ]' ]]
  # The key to begin shows no answer: its refusal is told on the desktop.
  [[ "$(timeout 5 ${ordinary} Begin)" == Refused.UnknownBackend.absent-fixture ]]
  for attempt in {1..50}; do
    [[ ! -s "$HOME/listener-notice" ]] || break
    sleep 0.1
  done
  [[ "$(grep -Fxc 'Recording did not start' "$HOME/listener-notice")" == 1 ]]
  grep -F 'absent-fixture' "$HOME/listener-notice"
  for request in Levels Subscribe; do
    stream_exit=0
    timeout 1 ${ordinary} "$request" > "$request.log" || stream_exit=$?
    [[ "$stream_exit" == 124 ]]
  done
  [[ "$(cat Levels.log)" == 'Level.Opened.0' ]]
  [[ "$(cat Subscribe.log)" == 'Subscribed.Opened.[]' ]]

  # The authored order is for new stores; it must not overwrite a stored order.
  [[ "$(timeout 5 ${meta} 'Configure.Order.[ openai-file ]')" == 'Configured.Order.[ openai-file ]' ]]
  stop_pair
  start_pair
  [[ "$(timeout 5 ${meta} Configuration | flat)" == *'[ openai-file ] Pasted Copied AsRecorded'* ]]
  stop_pair

  # Keep inode and bytes, never open the Nexus sockets, and reach the
  # notification program from the exact two packaged processes and launcher.
  truncate -s -1 "$matrix"
  inode=$(stat -c '%i' "$matrix")
  cp "$matrix" before
  status=0
  timeout 10 ${unit.ExecStart} > pair.log 2>&1 || status=$?
  [[ "$status" == 78 ]]
  [[ "$(stat -c '%i' "$matrix")" == "$inode" ]]
  cmp before "$matrix"
  [[ ! -S "$place/nexus" && ! -S "$place/nexus-meta" ]]
  grep -F "$matrix is truncated" pair.log
  grep -F 'restore a complete backup' pair.log
  if grep -E 'panicked|assertion failed|StoreAlreadyExists' pair.log; then
    exit 1
  fi
  [[ "$(grep -Fxc 'Listener did not start' "$HOME/listener-notice")" == 1 ]]
  grep -F "$matrix is truncated" "$HOME/listener-notice"
  grep -F 'restore a complete backup' "$HOME/listener-notice"
  touch "$out"
''
