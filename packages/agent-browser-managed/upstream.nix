{ pkgs, ... }:
let
  release = builtins.fromJSON (builtins.readFile ./release.json);
  inherit (release) version;
  target = release.targets.${pkgs.stdenv.hostPlatform.system};
  publisher = "https://github.com/vercel-labs/agent-browser";
  binary = pkgs.fetchurl {
    url = "${publisher}/releases/download/v${version}/${target.binary}";
    inherit (target) hash;
  };
  source = pkgs.fetchurl {
    url = "${publisher}/archive/refs/tags/v${version}.tar.gz";
    hash = release.sourceHash;
  };
in
pkgs.stdenvNoCC.mkDerivation {
  pname = "agent-browser";
  inherit version;
  dontUnpack = true;
  dontFixup = true;
  installPhase = ''
    runHook preInstall
    install -Dm755 ${binary} "$out/bin/agent-browser"
    mkdir -p "$out/skill-data"
    tar -xzf ${source} --strip-components=2 -C "$out/skill-data" "agent-browser-${version}/skills/agent-browser/"
    runHook postInstall
  '';
  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    "$out/bin/agent-browser" --version | grep -Fx "agent-browser ${version}"
    test -s "$out/skill-data/agent-browser/SKILL.md"
    runHook postInstallCheck
  '';
  meta = {
    homepage = publisher;
    mainProgram = "agent-browser";
    platforms = builtins.attrNames release.targets;
  };
}
