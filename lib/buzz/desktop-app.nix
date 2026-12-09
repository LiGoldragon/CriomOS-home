{
  pkgs,
  release,
  rustOverlay,
}:
let
  inherit (pkgs) lib;
  inherit (release) source;
  pname = "${release.launcher}-app";
  src = pkgs.fetchFromGitHub {
    inherit (source) owner repo rev;
    hash = source.sourceHash;
  };
  pnpm = pkgs.pnpm_11.override {
    inherit (source.pnpm) version hash;
    nodejs-slim = pkgs.nodejs-slim_24;
  };
  patches = map (name: ./. + "/${name}") source.patches;
  frontend = pkgs.stdenvNoCC.mkDerivation {
    pname = "${pname}-frontend";
    inherit src patches;
    inherit (release) version;
    strictDeps = true;
    nativeBuildInputs = [
      pkgs.nodejs_24
      pkgs.pnpmConfigHook
      pnpm
    ];
    pnpmDeps = pkgs.fetchPnpmDeps {
      inherit pname pnpm src;
      inherit (source.pnpm) fetcherVersion;
      hash = source.pnpm.depsHash;
    };
    buildPhase = ''
      runHook preBuild
      pnpm exec vitest run ${lib.escapeShellArgs source.frontendTests}
      pnpm build
      runHook postBuild
    '';
    installPhase = ''
      runHook preInstall
      cp -r dist "$out"
      runHook postInstall
    '';
  };
  toolchain = (rustOverlay.lib.mkRustBin { } pkgs).stable.${source.rustVersion}.minimal;
  rustPlatform = pkgs.makeRustPlatform {
    cargo = toolchain;
    rustc = toolchain;
  };
in
rustPlatform.buildRustPackage {
  inherit pname src;
  inherit (release) version;

  cargoDepsName = "${pname}-cargo-deps";
  inherit (source) cargoHash;
  strictDeps = true;
  dontUseCmakeConfigure = true;
  nativeBuildInputs = with pkgs; [
    cmake
    nodejs_24
    pkg-config
    rustPlatform.bindgenHook
  ];
  buildInputs = with pkgs; [
    alsa-lib
    dbus
    gtk3
    libayatana-appindicator
    librsvg
    openssl
    opus
    # A consuming Rust package set can select system SQLite for libsqlite3-sys.
    sqlite
    webkitgtk_4_1
    xdotool
  ];

  # The release's sign-in and key-backup defaults stay intact. The updater
  # is not configured: this executable is updated by the Home generation.
  env = source.buildEnvironment // {
    TAURI_CONFIG = builtins.toJSON { inherit (release) version; };
  };

  preBuild = ''
    # Use the crate's vendored AWS-LC; the pinned release needs its own API.
    unset AWS_LC_SYS_USE_SYSTEM
    cp -r ${frontend} dist
  '';

  buildFeatures = [ "tauri/custom-protocol" ];
  cargoBuildFlags = [
    "--locked"
    "--package"
    release.upstreamExecutable
    "--bin"
    release.upstreamExecutable
  ];

  # Native workspace tests can need desktops or live services. The frontend
  # tests and the check against the actual executable need neither.
  doCheck = false;
  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    node ${./verify-desktop-bundle.mjs} "$out/bin/${release.upstreamExecutable}" target
    runHook postInstallCheck
  '';
}
