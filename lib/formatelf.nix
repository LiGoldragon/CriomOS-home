{ pkgs }:

let
  inherit (pkgs)
    lib
    stdenv
    rustPlatform
    fetchFromGitHub
    makeSetupHook
    ;
  # 0.2.3 distinguishes TLS offsets from virtual addresses when moving ELF
  # sections, as needed by the vendor Electron executable.
  version = "0.2.3";
  src = fetchFromGitHub {
    owner = "Mic92";
    repo = "formatelf";
    rev = "15e0bba3dd3406d74ec68a8fc64078d6e5b19264";
    hash = "sha256-9Hc3jh0dFlm5GeqgFNGl09/KdekUeQKINVsJxh9N8cc=";
  };
  formatelf = rustPlatform.buildRustPackage {
    pname = "formatelf";
    inherit version src;
    cargoHash = "sha256-Iwt8ap+6KU2cWD+6HZKHFb8TPtx+LE3UqpC5IGLMJAc=";
    doCheck = false;
    postInstall = ''
      ln -s formatelf $out/bin/auto-formatelf
    '';
    meta = {
      description = "Modify the dynamic linker and RPATH of ELF executables";
      homepage = "https://github.com/Mic92/formatelf";
      license = lib.licenses.mit;
      maintainers = [ lib.maintainers.mic92 ];
      mainProgram = "formatelf";
      platforms = lib.platforms.linux;
    };
  };
in
makeSetupHook {
  name = "auto-formatelf-hook";
  propagatedBuildInputs = [
    formatelf
    stdenv.cc.bintools
  ];
  passthru.hideFromDocs = true;
  meta = {
    description = "Setup hook that patches ELF binaries via formatelf";
    license = lib.licenses.mit;
    maintainers = [ lib.maintainers.mic92 ];
    platforms = lib.platforms.linux;
  };
} "${src}/auto-formatelf-hook.sh"
