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
  beads = (prev.beads.override { buildGoModule = prev.buildGoModule.override { inherit go; }; }).overrideAttrs (finalAttrs: previousAttrs: {
    version = "1.3.1";
    src = final.fetchFromGitHub {
      owner = "gastownhall";
      repo = "beads";
      tag = "v${finalAttrs.version}";
      hash = "sha256-k3WUy0FWPoO7Ymu+FFgS2yYZ4u10Fb7mPBYqs17IP2U=";
    };
    vendorHash = "sha256-mnQo3S7JLrx0nY5EIP3qQVqWLTlisYhjJFzqgPD/xu8=";
    postPatch = (previousAttrs.postPatch or "") + ''
      test "$(grep -Fc 'newContent = \"#!/usr/bin/env sh\n\" + section' cmd/bd/hooks.go)" -eq 2
      test "$(grep -Fc 'replacement = \"#!/usr/bin/env sh\n\" + replacement' cmd/bd/hooks.go)" -eq 1
      test "$(grep -Fc 'remaining == \"\" || remaining == \"#!/usr/bin/env sh\" || remaining == \"#!/bin/sh\"' cmd/bd/hooks.go)" -eq 1
      test "$(grep -Fc 'strings.HasPrefix(contentStr, \"#!/usr/bin/env sh\n\")' cmd/bd/init_hooks_test.go)" -eq 1
      substituteInPlace cmd/bd/hooks.go \
        --replace-fail 'newContent = "#!/usr/bin/env sh\n" + section' 'newContent = "#!${final.runtimeShell}\n" + section' \
        --replace-fail 'replacement = "#!/usr/bin/env sh\n" + replacement' 'replacement = "#!${final.runtimeShell}\n" + replacement' \
        --replace-fail 'remaining == "" || remaining == "#!/usr/bin/env sh" || remaining == "#!/bin/sh"' 'remaining == "" || remaining == "#!${final.runtimeShell}" || remaining == "#!/usr/bin/env sh" || remaining == "#!/bin/sh"'
      substituteInPlace cmd/bd/init_hooks_test.go \
        --replace-fail 'strings.HasPrefix(contentStr, "#!/usr/bin/env sh\n")' 'strings.HasPrefix(contentStr, "#!${final.runtimeShell}\n")'
    '';
  });
}
