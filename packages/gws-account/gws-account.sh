export GOOGLE_WORKSPACE_CLI_KEYRING_BACKEND="${GOOGLE_WORKSPACE_CLI_KEYRING_BACKEND:-file}"
base="${XDG_CONFIG_HOME:-$HOME/.config}/gws"
case "${1:-}" in
  --help|-h)
    printf '%s\n' 'Usage: gws-account <account> <gws arguments...>' \
      '       gws-account --list' \
      'main uses the existing default sign-in; another account uses accounts/<address>/.' \
      'Each account signs in with gws-account <account> auth login.' \
      'Create its account directory first. Do not copy any sign-in between accounts.'
    exit 0
    ;;
  ''|--list)
    printf '%s\n' main
    if [[ -d "$base/accounts" ]]; then ls -1 "$base/accounts"; fi
    exit 0
    ;;
esac
account=$1
shift
if [[ "$account" = main ]]; then
  dir=$base
else
  dir="$base/accounts/$account"
  if [[ ! -d "$dir" ]]; then
    printf 'gws-account: no folder for %s. See gws-account --help.\n' "$account" >&2
    exit 2
  fi
  if [[ -f "$base/client_secret.json" && ! -e "$dir/client_secret.json" ]]; then
    install -m 600 -- "$base/client_secret.json" "$dir/client_secret.json"
  fi
fi
export GOOGLE_WORKSPACE_CLI_CONFIG_DIR="$dir"
exec gws "$@"
