{ pkgs, ... }:
let
  widget = ../../modules/home/profiles/min/noctalia-plugins/listener-level/level.luau;
  manifest = ../../modules/home/profiles/min/noctalia-plugins/listener-level/plugin.toml;
  sfwbar = ../../modules/home/profiles/min/sfwbar.nix;
  presentation = builtins.fromJSON (
    builtins.readFile ../../modules/home/profiles/min/listener-presentation.json
  );
  rendered = pkgs.replaceVars widget (pkgs.lib.mapAttrs (_: toString) presentation.bars // {
    STATUS_STREAM = "fixture-status-stream";
    LEVEL_STREAM = "fixture-level-stream";
    DISCONNECTED = presentation.stream.disconnected;
  });
in
pkgs.runCommand "listener-level-widget" { } ''
    set -eu
    ${pkgs.lua5_4}/bin/lua ${./level_behavior_test.lua} ${rendered}
    ${pkgs.python3}/bin/python - ${manifest} ${sfwbar} <<'PY'
  import pathlib
  import sys
  import tomllib

  manifest = tomllib.loads(pathlib.Path(sys.argv[1]).read_text())
  assert manifest["id"] == "criomos/listener-level"
  assert manifest["version"] == "1.4.0"
  assert manifest["plugin_api"] == 23
  assert manifest["widget"] == [{"id": "level", "entry": "level.luau"}]
  assert "panel" not in manifest
  sfwbar = pathlib.Path(sys.argv[2]).read_text()
  assert 'widget.listener-level.type = "criomos/listener-level:level";' in sfwbar
  assert '(listenerStream "Subscribe")' in sfwbar
  assert '(listenerStream "Levels")' in sfwbar
  assert "transcript-panel" not in sfwbar and "SOCAT" not in sfwbar
  PY
    touch "$out"
''
