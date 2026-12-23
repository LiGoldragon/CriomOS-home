{ inputs, pkgs, ... }:
let
  inherit (pkgs) lib;
  profile =
    edge: size:
    import ../../modules/home/profiles/min/dictation.nix {
      inherit inputs lib pkgs;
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
  selector =
    pkgs.writeText "listener-fixture-selector"
      module.xdg.configFile."nexus/listener.datom".text;
  listener = inputs.listener.packages.${pkgs.stdenv.hostPlatform.system}.default;
  listenerVersion =
    (builtins.fromTOML (builtins.readFile "${inputs.listener}/Cargo.toml")).workspace.package.version;
  ordinary = "${listener}/bin/listener";
  meta = "${listener}/bin/listener-meta";
  assertion = lib.assertMsg;
in
assert assertion (
  (profile true "Min").condition
  && !(profile true "Zero").condition
  && !(profile false "Max").condition
) "Listener must keep the edge / minimum Home gate";
assert assertion (
  builtins.attrNames binds == [ "Mod+Alt+V" "Mod+C" "Mod+V" "Mod+Z" ]
  && binds."Mod+C".action.command == [ ordinary "Begin" ]
  && binds."Mod+V".action.command == [ ordinary "End" ]
  && binds."Mod+Z".action.command == [ ordinary "Cancel" ]
  && binds."Mod+Alt+V".action.command == [ ordinary "Recall" ]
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
assert assertion (
  !(unit ? EnvironmentFile) && listenerVersion == "1.6.0"
) "Listener must serve the exact v1 pair without the legacy environment file";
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
  cp ${selector} "$XDG_CONFIG_HOME/nexus/listener.datom"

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
      if [[ "$(timeout 2 ${ordinary} Jobs 2>/dev/null)" == 'JobsListed.[]' ]]; then
        return
      fi
      kill -0 "$pair_pid" 2>/dev/null || break
      sleep 0.1
    done
    cat pair.log >&2
    exit 1
  }

  start_pair
  test -e "$XDG_STATE_HOME/nexus/listener/listener.matrix"
  created="$(timeout 5 ${meta} Configuration)"
  [[ "$created" == Configuration.* ]]
  [[ "$created" == *'OpenAiRealtimeTranscription.{ 24000 100 100 }'* ]]
  [[ "$created" == *'gpt-live-transcribe'*'openai/api-key'* ]]
  grep -Eq '^[[:space:]]+\[ realtime-gpt-transcribe \]$' <<<"$created"
  grep -Eq '^[[:space:]]+Pasted$' <<<"$created"
  grep -Eq '^[[:space:]]+Copied$' <<<"$created"
  [[ "$created" == *'Said.«No speech was heard in the audio.»'* ]]
  [[ "$created" == *"$XDG_STATE_HOME/nexus/listener/audio"* ]]
  [[ "$created" == *"$XDG_STATE_HOME/nexus/listener/live"* ]]
  [[ "$created" == *'/bin/wl-copy'* ]]
  flat=$(tr '\n' ' ' <<<"$created" | tr -s ' ')
  [[ "$flat" == *'openai-file OpenAiTranscription https://api.openai.com gpt-transcribe openai/api-key «» «Transcribe spoken English as dictated text.'* ]]
  [[ "$flat" == *'realtime OpenAiRealtimeTranscription.{ 24000 100 100 } wss://api.openai.com/v1/realtime?intent=transcription gpt-live-transcribe openai/api-key en «Write what I say, including every hesitation and restart.» 30 }'* ]]
  [[ "$flat" == *'realtime-gpt-transcribe OpenAiRealtimeTranscription.{ 24000 100 100 } wss://api.openai.com/v1/realtime?intent=transcription gpt-transcribe openai/api-key en «Write what I say, including every hesitation and restart.» 180 }'* ]]
  [[ "$flat" == *'[ Mentci Criome CriomOS Lojix Psyche psychic Soma edition Criad ]'* ]]
  [[ "$flat" == *'{ -50 86399999 86400 « » } 5 0 2 5'*'Default Listener 48000 Mono'* ]]
  [[ "$flat" == *'Pasted Copied AsRecorded'* ]]
  [[ "$flat" == *'SyncEachPage Interrupt 50 }'* ]]
  [[ "$(timeout 5 ${ordinary} End)" == 'Ended.Unchanged' ]]
  level_exit=0
  timeout 2 ${ordinary} Levels > level.log || level_exit=$?
  [[ "$level_exit" == 124 ]]
  [[ "$(cat level.log)" == 'Level.Opened.0' ]]
  [[ "$(timeout 5 ${meta} Configure.RetranscriptionDelivery.Pasted)" == 'Configured.RetranscriptionDelivery.Pasted' ]]
  stop_pair

  start_pair
  reopened="$(timeout 5 ${meta} Configuration)"
  expected=$(sed -E 's/^([[:space:]]*)Copied$/\1Pasted/' <<<"$created")
  [[ "$reopened" == "$expected" ]]
  [[ "$(timeout 5 ${meta} Configure.RetranscriptionDelivery.Copied)" == 'Configured.RetranscriptionDelivery.Copied' ]]
  [[ "$(timeout 5 ${meta} Configuration)" == "$created" ]]

  # Each order is a selection, not an implicit fallback.
  select_backend() {
    local name="$1"
    [[ "$(timeout 5 ${meta} "Configure.Order.[ $name ]")" == "Configured.Order.[ $name ]" ]]
    grep -Fx "  [ $name ]" <<<"$(timeout 5 ${meta} Configuration)"
  }
  select_backend realtime
  select_backend realtime-gpt-transcribe
  select_backend openai-file

  # Recreate the incumbent's format-4 configuration, then apply the 30t1 owner
  # selection and whole-turn owner changes to the existing Matrix. A Create-only
  # seed cannot make them persist.
  [[ "$(timeout 5 ${meta} Configure.RemoveBackend.realtime-gpt-transcribe)" == 'Configured.RemoveBackend.realtime-gpt-transcribe' ]]
  [[ "$(timeout 5 ${meta} Configure.Reopenings.3)" == 'Configured.Reopenings.3' ]]
  [[ "$(timeout 5 ${meta} 'Configure.Segmenting.{ -50 600 30 « » }')" == 'Configured.Segmenting.{ -50 600 30 « » }' ]]
  incumbent="$(timeout 5 ${meta} Configuration)"
  [[ "$incumbent" != *'realtime-gpt-transcribe'* ]]
  [[ "$(timeout 5 ${meta} 'Remember.{ 1797508800 «30t1 private history witness» }')" == Remembered.* ]]
  remembered="$(timeout 5 ${ordinary} History)"
  [[ "$remembered" == HistoryListed.*'30t1 private history witness'* ]]
  stop_pair

  start_pair
  [[ "$(timeout 5 ${meta} Configuration)" == "$incumbent" ]]
  [[ "$(timeout 5 ${ordinary} History)" == "$remembered" ]]
  [[ "$(timeout 5 ${meta} 'Configure.Backend.{ realtime-gpt-transcribe OpenAiRealtimeTranscription.{ 24000 100 100 } wss://api.openai.com/v1/realtime?intent=transcription gpt-transcribe «openai/api-key» en «Write what I say, including every hesitation and restart.» 180 }')" == Configured.Backend.* ]]
  [[ "$(timeout 5 ${meta} Configure.Reopenings.0)" == 'Configured.Reopenings.0' ]]
  select_backend realtime-gpt-transcribe
  [[ "$(timeout 5 ${meta} 'Configure.Segmenting.{ -50 86399999 86400 « » }')" == 'Configured.Segmenting.{ -50 86399999 86400 « » }' ]]
  [[ "$(timeout 5 ${meta} Configuration)" == "$created" ]]
  stop_pair

  start_pair
  [[ "$(timeout 5 ${meta} Configuration)" == "$created" ]]
  [[ "$(timeout 5 ${ordinary} History)" == "$remembered" ]]
  stop_pair
  touch "$out"
''
