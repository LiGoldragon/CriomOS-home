{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
{
  options.criomosHome.curriculum = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = config.criomosHome.flowAgentStack.enable;
      description = "Default for Context Skills on a target with retained Curriculum source checkouts.";
    };
    client = lib.mkOption {
      type = lib.types.package;
      default = pkgs.callPackage ../../../../packages/curriculum-resolver-deployment { inherit inputs; };
      description = "The package supplying the bare ordinary Curriculum command on PATH.";
    };
  };

  config.home.packages = [ config.criomosHome.curriculum.client ];
}
