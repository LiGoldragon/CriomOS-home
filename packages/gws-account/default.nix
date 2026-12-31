{ pkgs, inputs, ... }:
let
  gws = pkgs.callPackage ../gws { inherit inputs; };
in
pkgs.writeShellApplication {
  name = "gws-account";
  runtimeInputs = [ gws pkgs.coreutils ];
  text = builtins.readFile ./gws-account.sh;
}
