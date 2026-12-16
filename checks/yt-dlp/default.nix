{
  inputs,
  pkgs,
  homePkgs ? inputs.pkgs.pkgs.extend (
    pkgs.lib.composeManyExtensions (import ../../overlays)
  ),
  ...
}:
let
  lib = homePkgs.lib;
  ytDlp = homePkgs.yt-dlp;
  nixpkgsYtDlp = inputs.nixpkgs.legacyPackages.${homePkgs.stdenv.hostPlatform.system}.yt-dlp;
  profileAggregate = import ../../modules/home/default.nix {
    flake = null;
    inputs = null;
  };
  profileImports =
    (profileAggregate {
      config = { };
      inherit lib;
    }).imports;
  minProfile = ../../modules/home/profiles/min;
  mediumProfile = ../../modules/home/profiles/med;
  minModule = import minProfile {
    inherit lib;
    pkgs = homePkgs;
    criomos-lib = null;
    user = {
      useColemak = false;
      hasPublicKey = false;
      publicKeys = [ ];
      gitSigningKey = null;
      matrixId = null;
      size = "Medium";
      isMultimediaDev = false;
      emailAddress = "yt-dlp-check@example.invalid";
      githubId = "yt-dlp-check";
      name = "yt-dlp check";
    };
    # The real projection, not a hand-written shape. See fixtures/horizon.nix.
    horizon = import ../../fixtures/horizon.nix;
    config.criomosHome.rustIteration.toolchain = null;
    inputs = { };
    hexis = null;
    rustToolchain = null;
  };
  mediumModule = import mediumProfile {
    inherit lib;
    pkgs = homePkgs;
    user = {
      githubId = "yt-dlp-check";
      useColemak = false;
      size = "Medium";
    };
  };
  moduleContent =
    module:
    if module ? config && module.config ? content then
      module.config.content
    else if module ? content then
      module.content
    else
      module;
  minPackages = (moduleContent minModule).home.packages;
  mediumPackages = (moduleContent mediumModule).home.packages;
  importsProfile = profile: builtins.any (module: toString module == toString profile) profileImports;
in
assert !(inputs ? yt-dlp);
assert ytDlp.src == nixpkgsYtDlp.src;
assert ytDlp.version == nixpkgsYtDlp.version;
assert importsProfile minProfile;
assert importsProfile mediumProfile;
assert builtins.elem homePkgs.mpv minPackages;
assert builtins.elem ytDlp mediumPackages;
homePkgs.runCommand "yt-dlp-from-nixpkgs"
  {
    inherit ytDlp;
  }
  ''
    test -x "$ytDlp/bin/yt-dlp"
    test "$("$ytDlp/bin/yt-dlp" --version)" = "${nixpkgsYtDlp.version}"
    touch "$out"
  ''
