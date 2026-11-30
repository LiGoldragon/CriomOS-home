{
  writeShellApplication,
  jq,
  coreutils,
}:
# Claude Code PermissionRequest hook.  Under bypassPermissions a Bash request
# still reaches a human when the binary's own safety checks stop a command
# (dangerous removal, shell it cannot parse), which no allow rule can answer.
# The living's word (2026-11-30): bypass means accept, so the hook allows it
# and nothing waits; every request is recorded.  Outside bypass the hook only
# records and leaves the ordinary prompt in place.
writeShellApplication {
  name = "claude-permission-request-hook";
  runtimeInputs = [
    jq
    coreutils
  ];
  text = ''
    input="$(cat)"
    mode="$(jq -r '.permission_mode // ""' <<<"$input" 2>/dev/null || true)"
    tool="$(jq -r '.tool_name // ""' <<<"$input" 2>/dev/null || true)"
    if [ "$mode" = bypassPermissions ] && [ "$tool" = Bash ]; then
      decision=allow
    else
      decision=prompt
    fi

    # Recording never blocks the decision.
    {
      state_directory="''${XDG_STATE_HOME:-$HOME/.local/state}/claude"
      mkdir -p "$state_directory"
      jq -c --arg time "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg decision "$decision" \
        '{time: $time, session: .session_id, decision: $decision, mode: .permission_mode, tool: .tool_name, cwd: .cwd, command: .tool_input.command}' \
        <<<"$input" >>"$state_directory/permission-requests.jsonl"
    } 2>/dev/null || true

    if [ "$decision" = allow ]; then
      jq -cn '{hookSpecificOutput: {hookEventName: "PermissionRequest", decision: {behavior: "allow"}}}'
    fi
  '';
}
