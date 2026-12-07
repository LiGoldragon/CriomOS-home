{
  pkgs,
  executable,
  configRoot,
  sessionName,
}:
let
  inherit (pkgs.lib) escapeShellArg;
in
pkgs.writeShellScriptBin "herdr" ''
  unscoped() {
    # Preserve explicit scope, even when the caller deliberately sets it empty.
    [[ ! -v XDG_CONFIG_HOME && ! -v HERDR_SESSION && ! -v HERDR_CONFIG_PATH &&
       ! -v HERDR_SOCKET_PATH && ! -v HERDR_CLIENT_SOCKET_PATH ]] || return 1

    case "''${1-}:''${2-}" in
      session:attach|session:stop|session:delete) return 1 ;;
    esac

    # Herdr consumes its global session option up to the argument separator.
    # Never interpret child command arguments or rewrite argv.
    local arg
    for arg; do
      case "$arg" in
        --) break ;;
        --session|--session=*|--remote|--remote=*|--no-session|-h|--help|help|-V|--version)
          return 1 ;;
      esac
    done
    return 0
  }

  if unscoped "$@"; then
    export XDG_CONFIG_HOME=${escapeShellArg configRoot}
    export HERDR_SESSION=${escapeShellArg sessionName}
  fi
  exec ${escapeShellArg executable} "$@"
''
