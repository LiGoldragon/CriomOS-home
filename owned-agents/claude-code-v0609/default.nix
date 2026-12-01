{
  pkgs,
  inputs ? null,
  applyPasteFormatterPatch ? true,
}:
let
  inherit (pkgs) lib stdenv;
  stock = pkgs.callPackage ../claude-code { inherit inputs; };
  fetchurlTemplate = import ../../lib/fetchurl-template.nix {
    inherit (pkgs) fetchurl;
    interpolate = import ../../lib/interpolate.nix;
  };
  platformSource = import ../../lib/platform-source.nix {
    inherit stdenv fetchurlTemplate;
  };
  releaseRoot = "https://storage.googleapis.com/claude-code-dist-86c565f3-f756-42ad-8dfa-d59b1c096819/claude-code-releases";
  source = platformSource {
    hashesFile = ./hashes.json;
    platforms.x86_64-linux = "linux-x64";
    urlTemplate = "${releaseRoot}/{version}/{platform}/claude";
  };
in
assert lib.assertMsg (
  stdenv.hostPlatform.system == "x86_64-linux"
) "The v0609 Claude package requires Anthropic's Linux x86-64 native layout.";
stock.overrideAttrs (old: {
  inherit (source) version src;
  nativeBuildInputs =
    old.nativeBuildInputs ++ lib.optionals applyPasteFormatterPatch [ pkgs.python3 ];
  postInstall =
    (old.postInstall or "")
    + lib.optionalString applyPasteFormatterPatch ''
      # Run on the pinned upstream ELF, before the shared packaging hooks.
      python3 ${./patch-paste-formatter.py} "$out/bin/claude"
    '';
  passthru = old.passthru // {
    updater = old.passthru.updater // {
      platforms = source.updater.platforms;
      script = ./update.py;
    };
    updateScript = [
      (lib.getExe pkgs.python3)
      ./update.py
    ];
  };
  meta = old.meta // {
    platforms = source.platforms;
  };
})
