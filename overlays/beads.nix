{ inputs }:
final: prev:
let
  # beads >= 1.2 declares `go 1.26.5`; the pinned nixpkgs ships an older 1.26
  # patch release, so build bd with the current 1.26 toolchain.
  go = prev.go_1_26.overrideAttrs (_: rec {
    version = "1.26.10";
    src = final.fetchurl {
      url = "https://go.dev/dl/go${version}.src.tar.gz";
      hash = "sha256-/WPog7ovK/ypPBZGsx6+9j4rHk0rMXyXidl2po2B828=";
    };
  });
in
{
  beads = (prev.beads.override { buildGoModule = prev.buildGoModule.override { inherit go; }; }).overrideAttrs (finalAttrs: _: {
    version = "1.3.1";
    src = final.fetchFromGitHub {
      owner = "gastownhall";
      repo = "beads";
      tag = "v${finalAttrs.version}";
      hash = "sha256-k3WUy0FWPoO7Ymu+FFgS2yYZ4u10Fb7mPBYqs17IP2U=";
    };
    vendorHash = "sha256-mnQo3S7JLrx0nY5EIP3qQVqWLTlisYhjJFzqgPD/xu8=";
  });
}
