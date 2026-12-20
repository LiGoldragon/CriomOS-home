# shellcheck shell=bash
# Configuration is data, not sourced shell code. The unit supplies the Flow
# client and invokes this poll; BeatMinutes still controls whether it reports.
configuration=
flow=
start_timeout=
codex=
force=0
dry=0
while (($#)); do
  case $1 in
    --config) configuration=${2:?missing configuration path}; shift ;;
    --flow) flow=${2:?missing Flow client}; shift ;;
    --start-timeout-seconds) start_timeout=${2:?missing unit start deadline}; shift ;;
    --codex) codex=${2:?missing Codex executable}; shift ;;
    --now) force=1 ;;
    --dry-run) dry=1 ;;
    *) printf 'usage-heartbeat: unexpected argument: %s\n' "$1" >&2; exit 2 ;;
  esac
  shift
done
: "${configuration:?usage-heartbeat requires --config}" "${flow:?usage-heartbeat requires --flow}" \
  "${start_timeout:?usage-heartbeat requires --start-timeout-seconds}" \
  "${codex:?usage-heartbeat requires --codex}"

# Compare decimal strings before converting: Bash arithmetic silently wraps.
positive_integer() {
  local name=$1 input=$2 maximum=$3 value LC_ALL=C
  if [[ ! $input =~ ^[0-9]+$ ]]; then
    printf 'usage-heartbeat: %s must be a positive integer\n' "$name" >&2
    return 2
  fi
  value=${input#"${input%%[!0]*}"}
  if [[ -z $value ]]; then
    printf 'usage-heartbeat: %s must be a positive integer\n' "$name" >&2
    return 2
  fi
  if (( ${#value} > ${#maximum} )) \
    || { (( ${#value} == ${#maximum} )) && [[ $value > $maximum ]]; }; then
    printf 'usage-heartbeat: %s overflows its duration (maximum %s)\n' "$name" "$maximum" >&2
    return 2
  fi
  printf '%s\n' "$value"
}

declare -A settings=()
line_number=0
while IFS= read -r line || [[ -n $line ]]; do
  ((++line_number))
  if [[ $line == ";"* || $line =~ ^[[:space:]]*$ ]]; then
    continue
  fi
  if [[ ! $line =~ ^([A-Za-z][A-Za-z0-9_]*)=(.*)$ ]]; then
    printf 'usage-heartbeat: malformed configuration line %s\n' "$line_number" >&2
    exit 2
  fi
  key=${BASH_REMATCH[1]}
  value=${BASH_REMATCH[2]}
  if [[ ${settings[$key]+present} ]]; then
    printf 'usage-heartbeat: duplicate configuration key: %s\n' "$key" >&2
    exit 2
  fi
  if [[ ! $value =~ [^[:space:]] ]]; then
    printf 'usage-heartbeat: empty configuration value: %s\n' "$key" >&2
    exit 2
  fi
  settings["$key"]=$value
done < "$configuration"

for key in BeatMinutes StatePath ReportDirectory NoticeAddress ClaudeCredentialsPath \
  ClaudeUsageUrl ClaudeBetaHeader ClaudeWindows ClaudeScopedLimits ClaudeTimeoutSeconds \
  CodexTimeoutSeconds FlowTimeoutSeconds; do
  if [[ ! ${settings[$key]+present} ]]; then
    printf 'usage-heartbeat: missing configuration key: %s\n' "$key" >&2
    exit 2
  fi
done

maximum_beat_minutes=@maximumBeatMinutes@
maximum_timeout_seconds=@maximumTimeoutSeconds@
beat_minutes=$(positive_integer BeatMinutes "${settings[BeatMinutes]}" "$maximum_beat_minutes")
claude_timeout=$(positive_integer ClaudeTimeoutSeconds "${settings[ClaudeTimeoutSeconds]}" "$maximum_timeout_seconds")
codex_timeout=$(positive_integer CodexTimeoutSeconds "${settings[CodexTimeoutSeconds]}" "$maximum_timeout_seconds")
flow_timeout=$(positive_integer FlowTimeoutSeconds "${settings[FlowTimeoutSeconds]}" "$maximum_timeout_seconds")
start_timeout=$(positive_integer StartTimeoutSeconds "$start_timeout" "$maximum_timeout_seconds")
# The three individually bounded durations can be added without overflow.
call_budget=$((claude_timeout + codex_timeout + flow_timeout))
if ((call_budget >= start_timeout)); then
  printf 'usage-heartbeat: per-call deadlines total %ss; must be less than StartTimeoutSeconds=%ss\n' \
    "$call_budget" "$start_timeout" >&2
  exit 2
fi

state=${settings[StatePath]}
report_directory=${settings[ReportDirectory]}
last=
pending=
if [[ -e $state ]]; then
  last=$(sed -n '/^LastBeat=/{ s/^LastBeat=//; p; q; }' "$state")
  pending=$(sed -n '/^PendingReport=/{ s/^PendingReport=//; p; q; }' "$state")
fi

write_beat_state() {
  {
    if [[ -e $state ]]; then
      sed '/^LastBeat=/d; /^PendingReport=/d' "$state"
    fi
    if [[ -n $last ]]; then
      printf 'LastBeat=%s\n' "$last"
    fi
    if [[ -n $pending ]]; then
      printf 'PendingReport=%s\n' "$pending"
    fi
  } > "$state.new"
  mv -- "$state.new" "$state"
}

if [[ -n $pending && ! -e $pending ]]; then
  printf 'usage-heartbeat: pending report is missing: %s\n' "$pending" >&2
  pending=
  if [[ $dry == 0 ]]; then
    write_beat_state
  fi
fi

sample_report() (
  work=$(mktemp -d) || exit
  trap 'rm -rf -- "$work"' EXIT

  # Feed the credential as a header on stdin, never in argv.
  if code=$(jq -er '.claudeAiOauth.accessToken | strings' "${settings[ClaudeCredentialsPath]}" \
    | sed 's/^/Authorization: Bearer /' \
    | curl --silent --show-error --max-time "$claude_timeout" \
        --output "$work/claude" --write-out '%{http_code}' \
        --header @- --header "${settings[ClaudeBetaHeader]}" "${settings[ClaudeUsageUrl]}") \
    && [[ $code == 200 ]] \
    && claude=$(jq -r --arg w "${settings[ClaudeWindows]}" --arg s "${settings[ClaudeScopedLimits]}" '
      ($w | split(",")) as $w | ($s | split(",")) as $s
      | [ ($w[] as $k | .[$k] | select(type=="object" and .utilization!=null)
            | "| Claude \($k) | \(.utilization_precise // .utilization)% | \(.resets_at) |"),
          ((.limits // [])[] | select(.kind=="weekly_scoped" and (.scope_key as $k | $s | index($k)) and .percent!=null)
            | "| Claude seven_day_\(.scope_key) | \(.percent_precise // .percent)% | \(.resets_at) |") ]
      | join("\n")' "$work/claude"); then
    :
  else
    claude="| Claude | reading failed: HTTP ${code:-none} | |"
  fi

  if timeout --signal=KILL "$codex_timeout" codex-usage --json --codex "$codex" > "$work/codex" \
    && codex_rows=$(jq -r '
      .rateLimits.primary as $p
      | "| OpenAI week (Codex \(.rateLimits.planType)) | \($p.usedPercent)% | \($p.resetsAt | todate) |",
        "| OpenAI ordinary usage allowed | \(.ordinaryUsageAllowed) | |",
        "| OpenAI reset credits available | \(.rateLimitResetCredits.availableCount // 0) | soonest expiry \([.rateLimitResetCredits.credits[]? | select(.status=="available") | .expiresAt] | min | if . == null then "none" elif type=="number" then todate else . end) |"' "$work/codex"); then
    :
  else
    codex_rows="| OpenAI | reading failed | |"
  fi

  printf '# Usage, %s\n\n| Window | Used | Resets |\n|---|---|---|\n%s\n%s\n' \
    "$stamp" "$claude" "$codex_rows"
)

if [[ -z $pending ]]; then
  now=$(date +%s)
  if [[ $force == 0 && -n $last ]] && ((now - last < beat_minutes * 60)); then
    exit 0
  fi
  stamp=$(date -d "@$now" +%Y-%m-%dT%H:%M:%S%:z)
  report="$report_directory/usage-$(date -d "@$now" +%Y%m%d-%H%M).md"
  body=$(sample_report)
  if [[ $dry == 1 ]]; then
    printf '%s\n%s\n' "$report" "$body"
    exit 0
  fi
  mkdir -p -- "$report_directory"
  printf '%s\n' "$body" > "$report"
  pending=$report
  write_beat_state
elif [[ $dry == 1 ]]; then
  printf '%s\n' "$pending"
  cat -- "$pending"
  exit 0
fi

if notice=$(timeout --signal=KILL "$flow_timeout" "$flow" "Send.{ ${settings[NoticeAddress]} Notice.$pending }"); then
  :
else
  client_exit=$?
  printf 'usage-heartbeat: Flow client exited %s while sending Notice for %s\n' "$client_exit" "$pending" >&2
  exit "$client_exit"
fi
case $notice in
  SendAccepted.*) ;;
  *) printf 'usage-heartbeat: Flow did not accept Notice: %s\n' "$notice" >&2; exit 1 ;;
esac
last=$(date +%s)
pending=
write_beat_state
