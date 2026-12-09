{ pkgs, rustOverlay }:
let
  inherit (pkgs) lib;
  release = builtins.fromJSON (builtins.readFile ./core.json);
  bins = release.clients // release.infrastructure;
  toolchain = (rustOverlay.lib.mkRustBin { } pkgs).stable.${release.rustVersion}.minimal;
  rustPlatform = pkgs.makeRustPlatform {
    cargo = toolchain;
    rustc = toolchain;
  };
in
rustPlatform.buildRustPackage {
  pname = "buzz-core";
  version = builtins.substring 0 12 release.rev;
  src = pkgs.fetchFromGitHub {
    inherit (release) owner repo rev;
    hash = release.sourceHash;
  };
  cargoDepsName = "buzz-cargo-deps";
  inherit (release) cargoHash;

  dontUseCmakeConfigure = true;
  nativeBuildInputs = with pkgs; [
    cmake
    pkg-config
  ];
  buildInputs = with pkgs; [
    alsa-lib
    openssl
  ];

  env = {
    BUZZ_SOURCE_SHA = release.rev;
    SQLX_OFFLINE = "true";
  };
  # The nixpkgs preConfigure hook selects system libraries after loading env.
  # Keep that policy for other libraries; only AWS-LC builds from source.
  preBuild = ''
    unset AWS_LC_SYS_USE_SYSTEM
  '';
  cargoBuildFlags =
    [ "--locked" ]
    ++ lib.concatMap (name: [ "--package" name ]) (builtins.attrNames bins)
    ++ lib.concatMap (name: [ "--bin" name ]) (builtins.attrValues bins);

  outputs = [ "out" "infrastructure" ];
  postInstall = ''
    mkdir -p "$infrastructure/bin"
    for bin in ${lib.escapeShellArgs (builtins.attrValues release.infrastructure)}; do
      mv "$out/bin/$bin" "$infrastructure/bin/"
    done
  '';

  # Upstream integration tests need running relays and external systems.
  # Only check installed artifacts, plus Sprig's non-runtime version command.
  doCheck = false;
  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    for bin in ${lib.escapeShellArgs (builtins.attrValues release.clients)}; do
      test -x "$out/bin/$bin"
    done
    for bin in ${lib.escapeShellArgs (builtins.attrValues release.infrastructure)}; do
      test -x "$infrastructure/bin/$bin"
      test ! -e "$out/bin/$bin"
    done
    "$out/bin/sprig" --version
    runHook postInstallCheck
  '';
  meta = {
    description = "Buzz headless clients, operator tools, and separately packaged infrastructure";
    homepage = "https://github.com/${release.owner}/${release.repo}";
    license = lib.licenses.asl20;
    inherit (release) platforms;
    mainProgram = release.clients.buzz-agent;
    outputsToInstall = [ "out" ];
  };
}
