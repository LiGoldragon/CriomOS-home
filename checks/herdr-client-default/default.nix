{ pkgs, ... }:
let
  probe = pkgs.writeShellScript "herdr-client-probe" ''
    printf '%s\n' "''${XDG_CONFIG_HOME-unset}" "''${HERDR_SESSION-unset}"
    for arg; do
      printf '<%s>\n' "$arg"
    done
  '';
  wrapper = import ../../lib/herdr-client-default.nix {
    inherit pkgs;
    executable = toString probe;
    configRoot = "/fixture/default root";
    sessionName = "default-place";
  };
in
pkgs.runCommand "herdr-client-default-check" { } ''
  unset XDG_CONFIG_HOME HERDR_SESSION HERDR_CONFIG_PATH HERDR_SOCKET_PATH HERDR_CLIENT_SOCKET_PATH

  check() {
    local wanted="$1"
    shift
    local actual
    actual="$("$@")"
    diff -u <(printf '%s\n' "$wanted") <(printf '%s\n' "$actual")
  }

  wrapped=${wrapper}/bin/herdr
  default_scope=$'/fixture/default root\ndefault-place'
  no_scope=$'unset\nunset'

  check "$default_scope" "$wrapped"
  check "$default_scope"$'\n<status>\n<server>' "$wrapped" status server
  check "$default_scope"$'\n<pane>\n<run>\n<-->\n<--session=child>\n<two words>\n<>' \
    "$wrapped" pane run -- --session=child 'two words' ""
  check "$no_scope"$'\n<--help>' "$wrapped" --help
  check "$no_scope"$'\n<--session=explicit>\n<status>\n<server>' \
    "$wrapped" --session=explicit status server
  check "$no_scope"$'\n<session>\n<attach>\n<explicit>' "$wrapped" session attach explicit
  check "$no_scope"$'\n<--remote>\n<user@host>' "$wrapped" --remote user@host
  check "$no_scope"$'\n<--no-session>' "$wrapped" --no-session
  check $'\nunset' env XDG_CONFIG_HOME= "$wrapped"
  check $'unset\nexplicit' env HERDR_SESSION=explicit "$wrapped"
  check "$no_scope" env HERDR_CONFIG_PATH=/fixture/config.toml "$wrapped"
  check "$no_scope" env HERDR_SOCKET_PATH=/fixture/api.sock "$wrapped"
  check "$no_scope" env HERDR_CLIENT_SOCKET_PATH=/fixture/client.sock "$wrapped"
  check $'/fixture/explicit root\nexplicit\n<status>\n<server>' \
    env XDG_CONFIG_HOME='/fixture/explicit root' HERDR_SESSION=explicit "$wrapped" status server

  touch "$out"
''
