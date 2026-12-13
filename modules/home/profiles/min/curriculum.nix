{
  inputs,
  lib,
  pkgs,
  ...
}:
{
  options.criomosHome.curriculum.enable = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = "Default for Context Skills on a target with retained Curriculum source checkouts.";
  };

  config.home.packages = [
    (pkgs.callPackage ../../../../packages/curriculum-resolver-deployment { inherit inputs; })
  ];
}
