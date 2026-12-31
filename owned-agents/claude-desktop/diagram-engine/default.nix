{ pkgs }:
let
  source = builtins.fromJSON (builtins.readFile ./package.json);
  release = builtins.fromJSON (builtins.readFile ./release.json);
in
pkgs.buildNpmPackage {
  pname = "claude-flowchart-elk";
  version = source.dependencies.mermaid;
  src = ./.;
  inherit (release) npmDepsHash;
  npmFlags = [ "--ignore-scripts" ];
  installPhase = ''
    runHook preInstall
    mkdir -p "$out"
    cp flowchart-elk.js bundle.json "$out/"
    runHook postInstall
  '';
}
