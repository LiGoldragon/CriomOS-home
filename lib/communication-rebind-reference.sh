set -eu
descriptor=$1
command=$2
socket=$3
backup=$4

# A Home without the scoped tool has no descriptor to bind.
test -e "$descriptor" || exit 0

umask 077
next=$(mktemp -- "$descriptor.XXXXXX")
trap 'rm -f -- "$next"' EXIT
jq -er --arg command "$command" --arg socket "$socket" '
  .mcpServers.direction_matrix |= (
    if (.command | type) != "string" or (.args | type) != "array"
        or (.args | length) != 1 or (.args[0] | type) != "string"
    then error("unexpected incumbent Direction Matrix descriptor")
    else
      (.args[0] | capture("^(?<prefix>\\s*\\{\\s*\\{\\s+)(?<body>.*)$"; "s")) as $arg
      | if ($arg.body | test("^direction_matrix\\s+")) then
          .args[0] = ($arg.prefix + $socket + " " + $arg.body)
        elif ($arg.body | startswith($socket + " ")) then .
        else error("wrong scoped Communication socket")
        end
      | .command = $command
    end
  )
' "$descriptor" > "$next"
# A previously bound tool stays byte-identical on fresh login.
if jq -en --slurpfile old "$descriptor" --slurpfile new "$next" '$old == $new' >/dev/null; then
  exit 0
fi
argument=$(jq -er '.mcpServers.direction_matrix.args[0]' "$next")
"$command" "$argument" </dev/null >/dev/null 2>&1 || {
    printf '%s\n' "The matched Communication MCP refused the proposed argument." >&2
    exit 1
}
# Retain the original return bytes across future package revisions.
if test ! -e "$backup"; then
  ( set -C; cat -- "$descriptor" > "$backup" )
fi
chmod --reference="$descriptor" "$next"
mv -T -- "$next" "$descriptor"
