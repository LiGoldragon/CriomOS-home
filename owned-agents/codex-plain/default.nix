{ pkgs, ... }:
let
  release = builtins.fromJSON (builtins.readFile ./release.json);
in
pkgs.callPackage ../codex {
  codexRelease = ../codex/releases + "/${release.version}.json";
}
