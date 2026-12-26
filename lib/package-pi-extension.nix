{
  pkgs,
  pname,
  src,
  meta,
}:
let
  manifest = builtins.fromJSON (builtins.readFile (src + "/package.json"));
  release = builtins.fromJSON (builtins.readFile (src + "/release.json"));
  package = builtins.head (builtins.attrNames manifest.dependencies);
in
pkgs.buildNpmPackage {
  inherit pname src meta;
  version = manifest.dependencies.${package};
  inherit (release) npmDepsHash;
  nodejs = pkgs.nodejs_24;
  # Pi supplies its own peer packages when it loads an extension.
  npmFlags = [ "--legacy-peer-deps" "--ignore-scripts" ];
  dontNpmBuild = true;

  installPhase = ''
    runHook preInstall
    packageSet="$out/share/pi-packages"
    mkdir -p "$packageSet"
    cp -r node_modules "$packageSet/"
    ln -s node_modules/${pkgs.lib.escapeShellArg package} "$packageSet/${pname}"
    test -f "$packageSet/${pname}/package.json"
    runHook postInstall
  '';
}
