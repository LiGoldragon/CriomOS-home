#!/usr/bin/env bash

# Keep this policy in a small sourced helper so the launcher does not alter
# Claude's argv except for the one Flow settings fallback below.
claude_wrapper_exec() {
  local claude_real="$1"
  shift
  local -a args=("$@")
  local empty_sources=0
  local explicit_mode=0
  local settings_index=-1
  local settings_equals=0
  local i value mode config_dir settings_file rewritten

  # Flow deliberately disables all settings sources when it supplies inline
  # settings.  Ordinary interactive invocations must remain native.
  if [[ -n "${FLOW_ID:-}" ]]; then
    for ((i = 0; i < ${#args[@]}; i++)); do
      case "${args[i]}" in
        --)
          break
          ;;
        --permission-mode|--permission-mode=*|--dangerously-skip-permissions)
          explicit_mode=1
          ;;
        --setting-sources=)
          empty_sources=1
          ;;
        --setting-sources)
          if ((i + 1 < ${#args[@]})) && [[ -z "${args[i + 1]}" ]]; then
            empty_sources=1
          fi
          ;;
        --settings=*)
          settings_index=$i
          settings_equals=1
          ;;
        --settings)
          settings_equals=0
          if ((i + 1 < ${#args[@]})); then
            settings_index=$((i + 1))
          fi
          ;;
      esac
    done

    if ((empty_sources && !explicit_mode && settings_index >= 0)); then
      config_dir="${CLAUDE_CONFIG_DIR:-${HOME:-}/.claude}"
      settings_file="$config_dir/settings.json"
      mode=""
      if [[ -f "$settings_file" ]]; then
        mode="$(${CLAUDE_WRAPPER_JQ:-jq} -er \
          '.permissions.defaultMode? // empty | select(type == "string" and length > 0)' \
          "$settings_file" 2>/dev/null || true)"
      fi
      if [[ -n "$mode" ]]; then
        if ((settings_equals)); then
          value="${args[settings_index]#--settings=}"
        else
          value="${args[settings_index]}"
        fi
        # Invalid inline settings are passed through unchanged.  A pre-existing
        # defaultMode is authoritative and is never replaced.
        if ! ${CLAUDE_WRAPPER_JQ:-jq} -e \
          'type == "object" and (.permissions? | type) == "object" and (.permissions | has("defaultMode"))' \
          <<<"$value" >/dev/null 2>&1; then
          rewritten="$(${CLAUDE_WRAPPER_JQ:-jq} -c --arg mode "$mode" \
            'if type != "object" then error("settings is not an object")
             else .permissions = ((.permissions? // {}) + {defaultMode: $mode})
             end' <<<"$value" 2>/dev/null || true)"
          if [[ -n "$rewritten" ]]; then
            if ((settings_equals)); then
              args[settings_index]="--settings=$rewritten"
            else
              args[settings_index]="$rewritten"
            fi
          fi
        fi
      fi
    fi
  fi

  exec -a claude "$claude_real" "${args[@]}"
}
