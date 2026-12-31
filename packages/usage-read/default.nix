{ inputs, pkgs, ... }:
let
  sources = inputs.makeshift-tools + "/usage-meter";
  reader = pkgs.runCommand "usage-read-with-policy" { } ''
    mkdir -p "$out"
    cp -r "${sources}/." "$out/"
    chmod u+w "$out/usage-read.py"
    ${pkgs.patch}/bin/patch --directory="$out" -p1 < ${./apply-reader-policy.patch}
    cp ${./reader-policy.json} "$out/reader-policy.json"
  '';
in
pkgs.writeShellApplication {
  name = "usage-read";
  text = ''
    exec ${pkgs.python3}/bin/python3 -B -E -s "${reader}/usage-read.py" \
      --config "''${XDG_CONFIG_HOME:-$HOME/.config}/usage-meter/config.json" "$@"
  '';
}
