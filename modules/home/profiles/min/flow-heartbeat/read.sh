#!/usr/bin/env bash
# The heartbeat's read: one plain-text report per wake; the thread copies it into its ledger.
# Usage: read.sh [SINCE]     SINCE is any time `date -d` reads; without it, the ledger's last heading.
# Read-only: it reads, and `git fetch` moves remote refs only. No `set -e`: each section stands alone.

# ---- configuration: every value changeable here ----------------------------------------------
LEDGER=@ledger@
CODE=@code@
GIT_FALLBACK=@gitFallback@
PRIMARY=@workspace@
REPOS=(
  protos datom-codec signal ethos-zero nexus
  flow signal-flow meta-signal-flow flow-nexus-tests
  capsule-nexus signal-capsule-nexus meta-signal-capsule-nexus capsule-nexus-tests
  belief-nexus signal-belief-nexus meta-signal-belief-nexus
  Curriculum signal-curriculum-nexus meta-signal-curriculum-nexus curriculum-nexus-tests
  orchestrate signal-orchestrate meta-signal-orchestrate
  lojix signal-lojix meta-signal-lojix
  horizon-rs memory-engine
  energy-nexus signal-energy-nexus meta-signal-energy-nexus energy-nexus-tests
  listener listener-library signal-listener meta-signal-listener listener-tests
  book-nexus
  codex-harness-nexus signal-codex-harness-nexus meta-signal-codex-harness-nexus codex-harness-nexus-tests
  harness-nexus-library claude-harness-nexus
  translator sema experiment-operation CriomOS
  psyche-belief mind-belief field-belief
)
FIRST_HOURS=6
HERDR=@herdr@      # Herdr; the session and its root are Flow's, read from its Configuration
PAGE_FLOWS=("Code PageBuilder" "Operation Book")
FETCH_TIMEOUT=30       # seconds for one repository's fetch
FETCH_JOBS=8           # fetches running at once
CODEX_SESSIONS='@codexSessions@'     # glob of Codex transcript roots
CLAUDE_PROJECTS=@claudeProjects@
BLOCKED_PATTERN='cannot|can.t|blocked|blocker|refused'
PAGE_CHARS=300
# idle harnesses: what is proposed to weaving for taking down
STANDING=("Direction System" "Direction Code" "Operation Commit" "Operation Weaving"
          "Operation Gathering" "Operation Assistance" "Operation Heartbeat" "Operation Mail"
          "Operation CriomOS" "Design System" "Design NexusOne" "Design EthosOne")
TAKEDOWN_IDLE_MINUTES=180      # a thread outside STANDING, idle or done this long, is proposed
SUBTHREAD_IDLE_MINUTES=60      # a Codex thread the app-server holds with no pane, idle this long, is proposed
CODEX_BIN=@codexBin@
CODEX_SOCKETS=(@codexSocket@)
HERE=@directory@
SETTINGS=$HERE/settings.datom   # FlowCommands, CountedSeats and ThreadReport are read from here
# ------------------------------------------------------------------------------------------------

# ---- settings.datom: the values the seat logic decides by ------------------------------------
# setting RECORD FIELD: the value of Field in the Record line (guillemets or a bare word).
setting() {
  grep -m1 "^$1\\." "$SETTINGS" 2>/dev/null \
    | sed -nE "s/.*[ {]$2\\.«([^»]*)».*/\1/p;t;s/.*[ {]$2\\.([^ }]+).*/\1/p"
}
FLOW_BIN=$(setting FlowCommands Flow)
FLOW_META=$(setting FlowCommands FlowMeta)
SEAT_ROLE=$(setting CountedSeats Role)
WORKING_WINDOW=$(setting CountedSeats WorkingWindowMinutes)
WORKING_PANE_STATUS=$(setting CountedSeats WorkingPaneStatus)
LARGE_PERCENT=$(setting ThreadReport LargePercent)
for need in FLOW_BIN FLOW_META SEAT_ROLE WORKING_WINDOW WORKING_PANE_STATUS LARGE_PERCENT; do
  [ -n "${!need}" ] || echo "unavailable: setting for $need missing from $SETTINGS"
done

TMP=$(mktemp -d 2>/dev/null || echo /tmp/heartbeat-read.$$)
mkdir -p "$TMP" 2>/dev/null
trap 'rm -rf "$TMP"' EXIT
NOW_EPOCH=$(date -u +%s)
iso() { date -u -d "@$1" +%Y-%m-%dT%H:%M:%SZ; }
one_line() { tr '\n\t' '  ' | sed 's/  */ /g'; }

# ---- SINCE -----------------------------------------------------------------------------------
SINCE_EPOCH=""
SINCE_SOURCE=""
if [ -n "$1" ]; then
  SINCE_EPOCH=$(date -u -d "$1" +%s 2>/dev/null)
  [ -n "$SINCE_EPOCH" ] && SINCE_SOURCE="argument '$1'" || echo "unavailable: SINCE argument '$1' not understood by date -d; falling back"
fi
if [ -z "$SINCE_EPOCH" ] && [ -r "$LEDGER" ]; then
  heading=$(grep '^## ' "$LEDGER" | tail -1 | sed 's/^## *//; s/ *$//')
  if [ -n "$heading" ]; then
    SINCE_EPOCH=$(date -u -d "$heading" +%s 2>/dev/null)
    [ -n "$SINCE_EPOCH" ] && SINCE_SOURCE="last ledger heading '$heading'" || echo "unavailable: ledger heading '$heading' not understood by date -d; falling back"
  fi
fi
if [ -z "$SINCE_EPOCH" ]; then
  SINCE_EPOCH=$((NOW_EPOCH - FIRST_HOURS * 3600))
  SINCE_SOURCE="now minus ${FIRST_HOURS} hours"
fi
SINCE=$(iso "$SINCE_EPOCH")
echo "SINCE $SINCE ($SINCE_SOURCE)"
echo "NOW $(iso "$NOW_EPOCH")"
echo

# ---- helpers for sessions and transcripts ----------------------------------------------------
# inspect_session FACULTY [EXPECTED_FLOW]: sets the exact I_FLOW I_UUID I_HARNESS, or I_ERR.
inspect_session() {
  I_FLOW=""; I_UUID=""; I_HARNESS=""; I_ERR=""
  local faculty=$1 expected=${2:-} out awake nodes node count
  out=$(timeout 20 "$FLOW_META" "Inspect.{ $faculty }" 2>&1)
  if [ -z "$out" ]; then I_ERR="Inspect gave no output"; return 1; fi
  awake=$(grep -oE "^Inspected\.\{ \{ \{ $faculty \} Awake\.[0-9a-f]{6,} " <<<"$out")
  if [ -z "$awake" ]; then I_ERR="Inspect did not show { $faculty } Awake ($(head -c 120 <<<"$out" | one_line))"; return 1; fi
  I_FLOW=${awake##*.}; I_FLOW=${I_FLOW% }
  if [ -n "$expected" ] && [ "$I_FLOW" != "$expected" ]; then
    I_ERR="Inspect flow $I_FLOW differs from MetaflowsWithIds flow $expected"; return 1
  fi
  nodes=$(grep -oE "Some\.\{ $I_FLOW [0-9a-f-]{36} (Claude|Codex)( |$)" <<<"$out")
  count=$(grep -c . <<<"$nodes")
  if [ "$count" -ne 1 ]; then I_ERR="Inspect has $count exact session bindings for flow $I_FLOW"; return 1; fi
  node=$nodes
  I_UUID=$(awk '{print $3}' <<<"$node"); I_HARNESS=$(awk '{print $4}' <<<"$node")
  return 0
}

# transcript_path HARNESS UUID: prints the transcript file.
transcript_path() {
  local f=""
  case "$1" in
    Codex)  f=$(find $CODEX_SESSIONS -name "rollout-*$2.jsonl" 2>/dev/null | head -1) ;;
    Claude) f=$(find "$CLAUDE_PROJECTS" -maxdepth 2 -name "$2.jsonl" 2>/dev/null | head -1) ;;
  esac
  [ -n "$f" ] && echo "$f"
}

# context_tokens HARNESS FILE: prints the context size of the last turn.
context_tokens() {
  case "$1" in
    Codex)
      tac "$2" 2>/dev/null | grep '"token_count"' | head -5 \
        | jq -r 'select(.payload.type=="token_count" and .payload.info != null) | .payload.info.last_token_usage.input_tokens' 2>/dev/null | head -1 ;;
    Claude)
      tac "$2" 2>/dev/null | grep '"type":"assistant"' | head -8 \
        | jq -r 'select(.type=="assistant" and .message.usage != null) | .message.usage | ((.input_tokens//0)+(.cache_read_input_tokens//0)+(.cache_creation_input_tokens//0))' 2>/dev/null | head -1 ;;
  esac
}

# last_message HARNESS FILE: prints the last assistant message's text.
last_message() {
  case "$1" in
    Codex)
      tac "$2" 2>/dev/null | grep '"role":"assistant"' | head -8 \
        | jq -r 'select(.type=="response_item" and .payload.type=="message" and .payload.role=="assistant") | [.payload.content[]? | select(.type=="output_text") | .text] | join("\n")' 2>/dev/null \
        | awk 'BEGIN{RS="\0"} NF{print; exit}' | head -c 4000 ;;
    Claude)
      tac "$2" 2>/dev/null | grep '"type":"assistant"' | head -40 \
        | jq -r 'select(.type=="assistant") | [.message.content[]? | select(.type=="text") | .text] | join("\n") | select(length>0)' 2>/dev/null \
        | head -c 4000 | awk 'BEGIN{RS="\0"} NF{print; exit}' ;;
  esac
}

# ---- 1. Commits ------------------------------------------------------------------------------
echo "### Commits"
(
  all=("${REPOS[@]}" primary)
  n=0
  for name in "${all[@]}"; do
    n=$((n+1))
    (
      if [ "$name" = primary ]; then dir=$PRIMARY
      elif [ -d "$CODE/$name/.git" ]; then dir=$CODE/$name
      elif [ -d "$GIT_FALLBACK/$name/.git" ]; then dir=$GIT_FALLBACK/$name
      else echo "missing $name" > "$TMP/c.$(printf %03d $n)"; exit 0; fi
      {
        ferr=$(timeout "$FETCH_TIMEOUT" git -C "$dir" fetch --quiet --all 2>&1 </dev/null | head -1)
        [ -n "$ferr" ] && echo "$name: fetch problem: $ferr"
        timeout 30 git -C "$dir" log --remotes --since="$SINCE" --format='%h %s' 2>&1 \
          | awk '!seen[$0]++' | sed "s|^|$name: |"
      } > "$TMP/c.$(printf %03d $n)"
    ) &
    while [ "$(jobs -rp | wc -l)" -ge "$FETCH_JOBS" ]; do sleep 0.2; done
  done
  wait
)
cat "$TMP"/c.* 2>/dev/null > "$TMP/commits.all"
grep -v '^missing ' "$TMP/commits.all" | grep -v ': fetch problem:' > "$TMP/commits.lines"
if [ -s "$TMP/commits.lines" ]; then cat "$TMP/commits.lines"; else echo "none"; fi
grep -E '^missing |: fetch problem:' "$TMP/commits.all"
echo

# ---- 2. Beads --------------------------------------------------------------------------------
echo "### Beads"
for kind in created closed; do
  if out=$(cd "$PRIMARY" && timeout 30 bd list --json --brief --all --${kind}-after "$SINCE" --limit 0 2>&1); then
    lines=$(jq -r '.[] | "\(.id) \(.title)"' <<<"$out" 2>/dev/null)
    if [ "$?" -ne 0 ]; then echo "$kind: unavailable: not JSON: $(head -c 150 <<<"$out" | one_line)"
    elif [ -z "$lines" ]; then echo "$kind: none"
    else sed "s/^/$kind: /" <<<"$lines"; fi
  else
    echo "$kind: unavailable: $(head -c 150 <<<"$out" | one_line)"
  fi
done
echo

# ---- 3. Requests -----------------------------------------------------------------------------
echo "### Requests"
if out=$(timeout 30 "$FLOW_BIN" 'Queues' 2>&1) && [ -n "$out" ]; then echo "$out"
else echo "unavailable: $(head -c 200 <<<"$out" | one_line)"; fi
echo

# ---- 4. Pages --------------------------------------------------------------------------------
echo "### Pages"
for addr in "${PAGE_FLOWS[@]}"; do
  if ! inspect_session "$addr"; then echo "{ $addr }: unavailable: $I_ERR"; continue; fi
  f=$(transcript_path "$I_HARNESS" "$I_UUID")
  if [ -z "$f" ]; then echo "{ $addr }: unavailable: no transcript for session $I_UUID ($I_HARNESS)"; continue; fi
  msg=$(last_message "$I_HARNESS" "$f")
  if [ -z "$msg" ]; then echo "{ $addr }: unavailable: no assistant message in $f"; continue; fi
  hit=$(grep -o -i -E "$BLOCKED_PATTERN" <<<"$msg" | head -1)
  if [ -n "$hit" ]; then verdict="BLOCKED (matched '$hit')"; else verdict="ok"; fi
  echo "{ $addr } flow $I_FLOW: $verdict"
  echo "  last message: $(printf '%s' "$msg" | one_line | head -c "$PAGE_CHARS")"
done
echo

# ---- seats: read once from Flow; "Code seats" and "Threads" both use them --------------------
# A seat is a faculty `{ Role Domain }` from MetaflowsWithIds. Its 0.98.4 Configuration record gives
# its model and effort, and (by model) the refresh size; Inspect takes the faculty itself.
# seats.tsv, tab separated, "-" where empty: faculty, flow id, model, model.effort, refresh size,
# session uuid, harness, transcript, transcript mtime, newest fiber mtime, pane status, pane line, error.
LIST=$(timeout 30 "$FLOW_BIN" 'MetaflowsWithIds' 2>&1)
CONF=$(timeout 60 "$FLOW_META" 'Configuration' 2>&1)
sed -E 's/\{ \{ [A-Za-z]+ [A-Za-z]+ \} [A-Z][A-Za-z]+ /\n&/g' <<<"$CONF" > "$TMP/conf.lines"
# Flow's Herdr session and that session's configuration root: the last two fields of the Nexus
# record that opens the Configuration (HerdrSessionName, HerdrConfigRoot).
HERDR_PLACE=$(grep -oE ' [0-9]+ (None|Some\.«[^»]*»|Some\.[^ {}«»]+) [^ {}«»]+ /[^ {}«»]* \}' <<<"$CONF" | head -1)
if [ -n "$HERDR_PLACE" ]; then
  HERDR_SESSION=$(awk '{print $(NF-2)}' <<<"$HERDR_PLACE")
  HERDR_ROOT=$(awk '{print $(NF-1)}' <<<"$HERDR_PLACE")
  PANES_RAW=$(XDG_CONFIG_HOME="$HERDR_ROOT" timeout 30 "$HERDR" --session "$HERDR_SESSION" agent list 2>&1)
else
  PANES_RAW="no Herdr session and root in Flow's Configuration"
fi
jq -r '.result.agents[] | [(.agent_session.value // "-"), (.terminal_title_stripped // "-"), (.agent_status // "-")] | @tsv' \
  <<<"$PANES_RAW" > "$TMP/panes.tsv" 2>/dev/null

# refresh_size MODEL: the model's refresh size from Configuration (alias -> model id -> size).
refresh_size() {
  local id
  id=$(grep -oE "\{ $1 [a-z][^ ]* \}" "$TMP/conf.lines" | head -1 | awk '{print $3}')
  [ -n "$id" ] && grep -oE "\{ $id [0-9]{4,} \}" "$TMP/conf.lines" | head -1 | awk '{print $3}'
}

# configured_model_effort MODEL: the model-qualified default effort from Configuration.
configured_model_effort() {
  grep -oE "\{ $1 $1\.[A-Z][A-Za-z]* \}" "$TMP/conf.lines" | head -1 | awk '{print $3}'
}

# Codex fibers: a subagent rollout names its parent thread in its first line ("parent_thread_id").
# child, parent, mtime of every rollout written within the look-back.
LOOKBACK=$(( WORKING_WINDOW > TAKEDOWN_IDLE_MINUTES ? WORKING_WINDOW : TAKEDOWN_IDLE_MINUTES ))
find $CODEX_SESSIONS -name 'rollout-*.jsonl' -mmin -"$LOOKBACK" 2>/dev/null | while read -r rf; do
  parent=$(head -1 "$rf" | grep -oE '"parent_thread_id":"[0-9a-f-]{36}"' | head -1 | cut -d'"' -f4)
  [ -n "$parent" ] || continue
  child=$(basename "$rf" .jsonl | grep -oE '[0-9a-f-]{36}$')
  printf '%s\t%s\t%s\n' "$child" "$parent" "$(stat -c %Y "$rf")"
done > "$TMP/codex-children.tsv"

# fiber_mtime HARNESS UUID TRANSCRIPT: epoch of the newest fiber (subagent) transcript, 0 when none.
fiber_mtime() {
  case "$1" in
    Claude)
      find "$(dirname "$3")/$2/subagents" -name 'agent-*.jsonl' -printf '%Ts\n' 2>/dev/null | sort -n | tail -1 | grep . || echo 0 ;;
    Codex)
      awk -F'\t' -v root="$2" '{p[$1]=$2; m[$1]=$3}
        END{ set[root]=1; for(i=0;i<4;i++) for(c in p) if(p[c] in set) set[c]=1
             max=0; for(c in set) if(c!=root && (c in m) && m[c]>max) max=m[c]; print max+0 }' "$TMP/codex-children.tsv" ;;
    *) echo 0 ;;
  esac
}

: > "$TMP/seats.tsv"
grep -oE '\{ \{ [A-Za-z]+ [A-Za-z]+ \} Awake\.[0-9a-f]+ \}' <<<"$LIST" \
  | sed -E 's/^\{ \{ ([A-Za-z]+ [A-Za-z]+) \} Awake\.([0-9a-f]+) \}$/\1\t\2/' > "$TMP/awake.tsv"
while IFS=$'\t' read -r faculty fid; do
  rec=$(grep -m1 "^{ { $faculty } " "$TMP/conf.lines")
  model=$(sed -nE 's/^\{ \{ [^}]+ \} ([A-Z][A-Za-z]*).*/\1/p' <<<"$rec")
  effort=$(grep -oE '\] (Default|[A-Z][A-Za-z]*\.[A-Z][A-Za-z]*) \}' <<<"$rec" | head -1 | sed -E 's/^\] //; s/ \}$//')
  if [ "$effort" = Default ]; then me=$(configured_model_effort "$model"); else me=$effort; fi
  size=$(refresh_size "$model")
  uuid=-; harness=-; f=-; tm=0; fm=0; err=-
  if [ -z "$rec" ] || [ -z "$model" ] || [ -z "$me" ]; then err="no complete Configuration record for { $faculty }"
  elif [ "${me%%.*}" != "$model" ]; then err="Configuration model $model differs from effort $me for { $faculty }"
  elif inspect_session "$faculty" "$fid"; then
    uuid=$I_UUID; harness=$I_HARNESS
    f=$(transcript_path "$harness" "$uuid")
    if [ -n "$f" ]; then
      tm=$(stat -c %Y "$f" 2>/dev/null || echo 0)
      fm=$(fiber_mtime "$harness" "$uuid" "$f")
    else f=-; err="no transcript for session $uuid ($harness)"; fi
  else err=$I_ERR; fi
  pane=-; pline=-
  if [ -s "$TMP/panes.tsv" ]; then
    pline=$(awk -F'\t' -v u="$uuid" '$1==u && u!="-"{print NR; exit}' "$TMP/panes.tsv")
    [ -n "$pline" ] || pline=$(awk -F'\t' -v t="{ $faculty }" '$2==t{print NR; exit}' "$TMP/panes.tsv")
    if [ -n "$pline" ]; then pane=$(sed -n "${pline}p" "$TMP/panes.tsv" | cut -f3); else pline=-; fi
  fi
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$faculty" "$fid" "${model:--}" "${me:--}" "${size:--}" \
    "$uuid" "$harness" "$f" "${tm:-0}" "${fm:-0}" "$pane" "$pline" "$err" >> "$TMP/seats.tsv"
done < "$TMP/awake.tsv"
mins_ago() { echo $(( (NOW_EPOCH - $1) / 60 )); }

# ---- 5. Code seats ---------------------------------------------------------------------------
echo "### Code seats"
if [ ! -s "$TMP/seats.tsv" ]; then
  echo "unavailable: no awake seats from MetaflowsWithIds ($(head -c 200 <<<"$LIST" | one_line))"
else
  awake_n=0; working_n=0; working_names=""
  while IFS=$'\t' read -r faculty fid model me size uuid harness f tm fm pane pline err; do
    [ "${faculty%% *}" = "$SEAT_ROLE" ] || continue
    awake_n=$((awake_n+1)); domain=${faculty#* }
    last=$tm; [ "$fm" -gt "$last" ] && last=$fm
    if [ "$pane" = "$WORKING_PANE_STATUS" ]; then state=working; reason="in a turn"
    elif [ "$tm" -gt 0 ] && [ "$(mins_ago "$tm")" -le "$WORKING_WINDOW" ]; then state=working; reason="transcript written $(mins_ago "$tm")m ago"
    elif [ "$fm" -gt 0 ] && [ "$(mins_ago "$fm")" -le "$WORKING_WINDOW" ]; then state=working; reason="fiber written $(mins_ago "$fm")m ago"
    elif [ "$last" -gt 0 ]; then state="not working"; reason="idle $(mins_ago "$last")m"
    else state="unknown"; reason="no transcript: $err"; fi
    if [ "$state" = working ]; then working_n=$((working_n+1)); working_names="$working_names, $domain"; fi
    echo "  $domain: $state ($reason) [$me, flow $fid, pane $pane]"
  done < "$TMP/seats.tsv"
  echo "$SEAT_ROLE seats working: $working_n of $awake_n awake (${working_names#, })"
fi
echo

# ---- 5b. Threads -----------------------------------------------------------------------------
echo "### Threads"
if ! jq -e '.result.agents | length >= 0' <<<"$PANES_RAW" >/dev/null 2>&1; then
  echo "unavailable: herdr agent list: $(head -c 200 <<<"$PANES_RAW" | one_line)"
elif [ ! -s "$TMP/seats.tsv" ]; then
  echo "unavailable: no awake seats from MetaflowsWithIds ($(head -c 200 <<<"$LIST" | one_line))"
else
  : > "$TMP/threads.tsv"; : > "$TMP/threads.all"; : > "$TMP/pane-lines"
  while IFS=$'\t' read -r faculty fid model me size uuid harness f tm fm pane pline err; do
    [ "$pline" != - ] && echo "$pline" >> "$TMP/pane-lines"
    role=${faculty%% *}
    rank=1; [ "$role" = Code ] && rank=0
    status=$pane; [ "$status" = - ] && status=no-pane
    head="$faculty $fid $status"; tail=" [$me]"
    last=$tm; [ "$fm" -gt "$last" ] && last=$fm
    idle=0; [ "$last" -gt 0 ] && idle=$(mins_ago "$last"); [ "$idle" -lt 0 ] && idle=0
    if [ "$pane" = "$WORKING_PANE_STATUS" ]; then label="last write ${idle}m"; else label="idle ${idle}m"; fi
    tokens=""; [ "$f" != - ] && tokens=$(context_tokens "$harness" "$f")
    if [ "$err" != - ]; then line="$head unavailable: $err$tail"; idle=0
    elif ! [[ "$tokens" =~ ^[0-9]+$ ]]; then line="$head $label context unavailable: no usage record in transcript$tail"
    elif [ "$size" = - ]; then line="$head $label context $tokens (unavailable: no refresh size for ${me%%.*})$tail"
    else
      pct=$(( tokens * 100 / size ))
      large=""; [ "$pct" -gt "$LARGE_PERCENT" ] && large=" LARGE"
      line="$head $label context $tokens (${pct}%)$large$tail"
    fi
    printf '%s\t%s\t%s\n' "$rank" "$idle" "$line" >> "$TMP/threads.all"
    # the idle-harness part reads only seats with a pane that is not working
    if [ "$pane" != - ] && [ "$pane" != "$WORKING_PANE_STATUS" ]; then
      printf '%s\t%s\t%s\n' "$rank" "$idle" "$line" >> "$TMP/threads.tsv"; fi
  done < "$TMP/seats.tsv"
  sort -t$'\t' -k1,1n -k2,2nr "$TMP/threads.all" | cut -f3
  total_panes=$(grep -c . "$TMP/panes.tsv"); matched=$(sort -u "$TMP/pane-lines" | grep -c .)
  [ "$total_panes" -gt "$matched" ] && echo "panes matching no awake seat: $((total_panes - matched))"
fi
echo

# ---- 6. Idle harnesses (placeholder; another part is added here later) -----------------------
echo "### Idle harnesses"
proposed=0
LOCKS=$(timeout 20 orchestrate 'Observe' 2>/dev/null)
case "$LOCKS" in
  Observed.\[*) ;;
  *) echo "unavailable: Orchestrate lock observation; no idle harness proposals"; exit 0 ;;
esac
if [ -s "$TMP/threads.tsv" ]; then
  while IFS=$'\t' read -r rank idle line; do
    read -r role domain flow status _ <<<"$line"
    faculty="$role $domain"; skip=""
    for s in "${STANDING[@]}"; do [ "$s" = "$faculty" ] && skip=1; done
    [ -n "$skip" ] && continue
    if [ "$idle" -ge "$TAKEDOWN_IDLE_MINUTES" ] && grep -qF " $flow [" <<<"$LOCKS"; then
      echo "kept: { $faculty } flow $flow holds an Orchestrate lock; its owner releases it first"; continue; fi
    if [ "$idle" -ge "$TAKEDOWN_IDLE_MINUTES" ]; then
      echo "TAKE DOWN thread { $faculty } flow $flow, $status, idle ${idle}m"; proposed=$((proposed+1)); fi
  done < "$TMP/threads.tsv"
fi
for sock in "${CODEX_SOCKETS[@]}"; do
  out=$(timeout 30 python3 -I "$HERE/codex-loaded.py" "$CODEX_BIN" "$sock" 2>&1)
  if [ $? -ne 0 ]; then echo "unavailable: app-server $sock: $(head -c 200 <<<"$out" | one_line)"; continue; fi
  echo "app-server $sock: $(grep -c . <<<"$out") threads loaded"
  while read -r id st _ idle _ parent name; do
    m=${idle%m}
    if [ "$parent" != - ] && [ "$st" != active ] && [ "$m" -ge "$SUBTHREAD_IDLE_MINUTES" ]; then
      echo "TAKE DOWN app-server thread $id, $st, idle ${m}m, no pane, sub-agent of $parent, socket $sock"; proposed=$((proposed+1)); fi
  done <<<"$out"
done
echo "proposed: $proposed (never a STANDING seat, a working thread, a Codex server, or the default session's Nexus, Herdr or curriculum)"
