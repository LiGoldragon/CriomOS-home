{ inputs, pkgs, ... }:
let
  lib = pkgs.lib;
  minProfile = ../../modules/home/profiles/min;
  minModule = import minProfile {
    inherit lib pkgs inputs;
    criomos-lib = inputs.criomos-lib;
    user = { size = "Min"; };
    horizon = { node = { name = "check"; }; };
    config = { };
    hexis = inputs.hexis;
    rustToolchain = null;
  };
  minImports = minModule.imports or [ ];
  piModels = toString ../../modules/home/profiles/min/pi-models.nix;
  piModule = builtins.head (builtins.filter (module: toString module == piModels) minImports);
  piConfig = piModule {
    inherit lib pkgs inputs;
    horizon = { node = { name = "check"; }; };
    user = { size = "Min"; };
    config = { };
    hexis = inputs.hexis;
  };
  activations = (piConfig.config or piConfig).home.activation;
in
assert builtins.any (module: toString module == piModels) minImports;
assert builtins.hasAttr "mergePiModels" activations;
assert builtins.hasAttr "mergePiTestingModels" activations;
pkgs.runCommand "pi-models-import" { } ''
  touch "$out"
''
