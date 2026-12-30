{ pkgs, inputs, ... }:
let
  system = pkgs.stdenv.hostPlatform.system;
  # Curriculum's executables, built per crate on Curriculum's own build base.
  # Without the text feature it builds no command and no translator.
  context = inputs.curriculum-source.inputs.base.lib.contexts.${system};
  runtime = (import "${inputs.curriculum-source}/Cargo.nix" {
    inherit (context) pkgs buildRustCrateForPkgs;
    defaultCrateOverrides = context.crateOverrides;
    rootFeatures = [ "default" "datom" "text" ];
  }).rootCrate.build;
  sourceRoot = homeDirectory: "${homeDirectory}/.local/state/curriculum-context";
  cli = pkgs.writeShellScriptBin "curriculum" ''
    exec ${runtime}/bin/curriculum "$@"
  '';
in
pkgs.runCommand "curriculum-resolver-deployment" {
  passthru = {
    inherit runtime sourceRoot;
  };
} ''
  mkdir -p "$out/bin"
  ln -s ${cli}/bin/curriculum "$out/bin/curriculum"
''
