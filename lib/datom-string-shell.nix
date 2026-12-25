# Render a filesystem path or place as one Datom string.
''
  datom_string() {
    local value=$1
    case "$value" in
      ""|*[[:space:]]*|*'['*|*']'*|*'{'*|*'}'*|*'⦃'*|*'⦄'*|*'⟦'*|*'⟧'*|*';'*|*'«'*|*'»'*|*'('*|*')'*|*'<'*|*'>'*|*'⟨'*|*'⟩'*|*'⟬'*|*'⟭'*|*'⟪'*|*'⟫'*|*'‹'*|*'›'*|*'⦅'*|*'⦆'*)
        value="''${value//\\/\\\\}"
        value="''${value//«/\\«}"
        value="''${value//»/\\»}"
        printf '«%s»' "$value"
        ;;
      *)
        printf '%s' "$value"
        ;;
    esac
  }
''
