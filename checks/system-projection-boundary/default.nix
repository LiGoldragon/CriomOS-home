{ pkgs, ... }:
pkgs.runCommand "system-projection-boundary" { nativeBuildInputs = [ pkgs.python3 ]; } ''
  python3 ${./test-scan.py} ${./scan.py} ${./policy.json}
  python3 ${./scan.py} ${./policy.json} ${../..}
  touch "$out"
''
