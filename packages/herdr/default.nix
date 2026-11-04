{ inputs, pkgs }:

let
  lockFile = ../../patches/herdr/quiet-hours-Cargo.lock;
in
inputs.herdr.packages.${pkgs.stdenv.hostPlatform.system}.herdr.overrideAttrs (previous: {
  patches = (previous.patches or [ ]) ++ [
    ../../patches/herdr/codex-executable-selection.patch
    ../../patches/herdr/quiet-hours.patch
  ];
  cargoDeps = pkgs.rustPlatform.importCargoLock { inherit lockFile; };
  postPatch = (previous.postPatch or "") + ''
    cp ${lockFile} Cargo.lock
  '';
})
