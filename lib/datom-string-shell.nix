# Render a filesystem path or place as one Datom string.
''
  datom_string() {
    case "$1" in
      ""|*[[:space:]]*|*'['*|*']'*|*'{'*|*'}'*|*'⦃'*|*'⦄'*|*'⟦'*|*'⟧'*|*';'*|*'«'*|*'»'*)
        printf '«%s»' "$1"
        ;;
      *)
        printf '%s' "$1"
        ;;
    esac
  }
''
