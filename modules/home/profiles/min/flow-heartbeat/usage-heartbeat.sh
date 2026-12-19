# shellcheck shell=bash
# Configuration is data, not sourced shell code. The unit supplies the Flow
# client and invokes this poll; BeatMinutes still controls whether it reports.
configuration=
flow=
codex=
force=0
dry=0
while (($#)); do
  case $1 in
    --config) configuration=${2:?missing configuration path}; shift ;;
    --flow) flow=${2:?missing Flow client}; shift ;;
    --codex) codex=${2:?missing Codex executable}; shift ;;
    --now) force=1 ;;
    --dry-run) dry=1 ;;
    *) printf 'usage-heartbeat: unexpected argument: %s\n' "$1" >&2; exit 2 ;;
  esac
  shift
done
: "${configuration:?usage-heartbeat requires --config}" "${flow:?usage-heartbeat requires --flow}" \
  "${codex:?usage-heartbeat requires --codex}"

declare -A settings=()
while IFS='=' read -r key value || [[ -n $key ]]; do
  if [[ $key == [A-Za-z]* ]]; then
    if [[ ${settings[$key]+present} ]]; then
      printf 'usage-heartbeat: duplicate configuration key: %s\n' "$key" >&2
      exit 2
    fi
    settings["$key"]=$value
  fi
done < "$configuration"

for key in BeatMinutes StatePath ReportDirectory NoticeAddress ClaudeCredentialsPath \
  ClaudeUsageUrl ClaudeBetaHeader ClaudeWindows ClaudeScopedLimits ClaudeTimeoutSeconds \
  CodexTimeoutSeconds; do
  if [[ ! ${settings[$key]+present} ]]; then
    printf 'usage-heartbeat: missing configuration key: %s\n' "$key" >&2
    exit 2
  fi
done

state=${settings[StatePath]:?usage-heartbeat requires StatePath}
beat_minutes=${settings[BeatMinutes]:?usage-heartbeat requires BeatMinutes}
report_directory=${settings[ReportDirectory]:?usage-heartbeat requires ReportDirectory}
now=$(date +%s)
last=
if [[ -e $state ]]; then
  last=$(sed -n '/^LastBeat=/{ s/^LastBeat=//; p; q; }' "$state")
fi
if [[ $force == 0 && -n $last ]] && ((now - last < beat_minutes * 60)); then
  exit 0
fi

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
stamp=$(date +%Y-%m-%dT%H:%M:%S%:z)

# Feed the credential as a header on stdin, never in argv.
if code=$(jq -er '.claudeAiOauth.accessToken | strings' "${settings[ClaudeCredentialsPath]}" \
    | sed 's/^/Authorization: Bearer /' \
    | curl --silent --show-error --max-time "${settings[ClaudeTimeoutSeconds]}" \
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

if timeout "${settings[CodexTimeoutSeconds]}" codex-usage --json --codex "$codex" > "$work/codex" \
    && codex_rows=$(jq -r '
      .rateLimits.primary as $p
      | "| OpenAI week (Codex \(.rateLimits.planType)) | \($p.usedPercent)% | \($p.resetsAt | todate) |",
        "| OpenAI ordinary usage allowed | \(.ordinaryUsageAllowed) | |",
        "| OpenAI reset credits available | \(.rateLimitResetCredits.availableCount // 0) | soonest expiry \([.rateLimitResetCredits.credits[]? | select(.status=="available") | .expiresAt] | min | if . == null then "none" elif type=="number" then todate else . end) |"' "$work/codex"); then
  :
else
  codex_rows="| OpenAI | reading failed | |"
fi

report="$report_directory/usage-$(date +%Y%m%d-%H%M).md"
body="# Usage, $stamp

| Window | Used | Resets |
|---|---|---|
$claude
$codex_rows"

if [[ $dry == 1 ]]; then
  printf '%s\n%s\n' "$report" "$body"
  exit 0
fi

mkdir -p -- "$report_directory"
printf '%s\n' "$body" > "$report"
notice=$("$flow" "Send.{ ${settings[NoticeAddress]} Notice.$report }")
case $notice in
  SendAccepted.*) ;;
  *) printf 'usage-heartbeat: Flow did not accept Notice: %s\n' "$notice" >&2; exit 1 ;;
esac
{
  if [[ -e $state ]]; then
    sed '/^LastBeat=/d' "$state"
  fi
  printf 'LastBeat=%s\n' "$now"
} > "$state.new"
mv -- "$state.new" "$state"
