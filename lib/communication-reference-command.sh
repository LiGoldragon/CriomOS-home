set -eu
descriptor=$1
command=$2
backup=$3

# Users without the scoped tool have no descriptor to repin.
test -e "$descriptor" || exit 0
current=$(jq -er '.mcpServers.direction_matrix.command | strings | select(length > 0)' "$descriptor")
test "$current" != "$command" || exit 0

umask 077
next=$(mktemp -- "$descriptor.XXXXXX")
trap 'if test -e "$next"; then unlink "$next"; fi' EXIT
jq --arg command "$command" '.mcpServers.direction_matrix.command = $command' "$descriptor" > "$next"
chmod --reference="$descriptor" "$next"
if ! test -e "$backup"; then
    cp --preserve=mode -- "$descriptor" "$backup"
fi
mv -T -- "$next" "$descriptor"
