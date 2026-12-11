#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
fake="$tmp/fake"
cat > "$fake" <<'FAKE'
#!/usr/bin/env bash
printf '%s\n' "$@" > "${CAPTURE:?}"
FAKE
chmod +x "$fake"
run() { env -i HOME="$HOME" PATH="$PATH" CAPTURE="$CAPTURE" "$@"; }
CAPTURE="$tmp/ordinary"
run bash -c 'source "$1/wrapper.sh"; claude_wrapper_exec "$2" --setting-sources= --settings "{}"' _ "$root" "$fake"
test "$(cat "$CAPTURE")" = '--setting-sources=
--settings
{}'
mkdir -p "$tmp/config"
printf '%s\n' '{"permissions":{"defaultMode":"acceptEdits"}}' > "$tmp/config/settings.json"
CAPTURE="$tmp/fallback"
run env FLOW_ID=flow-test CLAUDE_CONFIG_DIR="$tmp/config" bash -c 'source "$1/wrapper.sh"; claude_wrapper_exec "$2" --setting-sources= --settings "{\"permissions\":{\"deny\":[\"Bash\"]}}" --tools Read,Write,Edit --disallowedTools EndConversation' _ "$root" "$fake"
test "$(sed -n '3p' "$CAPTURE")" = '{"permissions":{"deny":["Bash"],"defaultMode":"acceptEdits"}}'
test "$(sed -n '4p' "$CAPTURE")" = '--tools'
test "$(sed -n '5p' "$CAPTURE")" = 'Read,Write,Edit'
test "$(sed -n '6p' "$CAPTURE")" = '--disallowedTools'
test "$(sed -n '7p' "$CAPTURE")" = 'EndConversation'
CAPTURE="$tmp/explicit"
run env FLOW_ID=flow-test CLAUDE_CONFIG_DIR="$tmp/config" bash -c 'source "$1/wrapper.sh"; claude_wrapper_exec "$2" --setting-sources "" --settings "{\"permissions\":{\"defaultMode\":\"dontAsk\"}}" --mcp-config x' _ "$root" "$fake"
test "$(sed -n '4p' "$CAPTURE")" = '{"permissions":{"defaultMode":"dontAsk"}}'
test "$(sed -n '5p' "$CAPTURE")" = '--mcp-config'
CAPTURE="$tmp/restrictions"
run env FLOW_ID=flow-test CLAUDE_CONFIG_DIR="$tmp/config" bash -c 'source "$1/wrapper.sh"; claude_wrapper_exec "$2" --setting-sources= --settings "{}" --permission-mode plan --dangerously-skip-permissions' _ "$root" "$fake"
test "$(sed -n '3p' "$CAPTURE")" = '{}'
test "$(sed -n '4p' "$CAPTURE")" = '--permission-mode'
test "$(sed -n '5p' "$CAPTURE")" = plan
test "$(sed -n '6p' "$CAPTURE")" = '--dangerously-skip-permissions'
CAPTURE="$tmp/missing"
run env FLOW_ID=flow-test CLAUDE_CONFIG_DIR="$tmp/no-config" bash -c 'source "$1/wrapper.sh"; claude_wrapper_exec "$2" --setting-sources= --settings "{}"' _ "$root" "$fake"
test "$(cat "$CAPTURE")" = '--setting-sources=
--settings
{}'
echo 'claude-code wrapper tests: ok'
