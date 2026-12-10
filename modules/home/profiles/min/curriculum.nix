# The user's Curriculum: one of the dedicated instances
# (curriculum-instances.nix), named here. The bare `curriculum` runs that
# instance's own CLI, from the same package as its Nexus, on that
# instance's socket; the Primary skills writer follows that instance's
# context (context-skills.nix). The shared curriculum-nexus.service is
# retired (a7pn, 62ae).
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.criomosHome.curriculum;
  instance = config.criomosHome.curriculumInstances.${cfg.instance};
  # The CLI finds its socket at $XDG_RUNTIME_DIR/curriculum/curriculum.sock,
  # so it is given the instance's own runtime directory, under the user's
  # runtime directory, as the instance's unit is.
  client = pkgs.writeShellScriptBin "curriculum" ''
    export XDG_RUNTIME_DIR="/run/user/$UID/${instance.runtimeHome}"
    exec ${instance.package}/bin/curriculum "$@"
  '';
in
{
  options.criomosHome.curriculum = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Give the user the bare curriculum client and the Primary workspace's skills, both from the Curriculum named by instance.";
    };
    instance = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "The Curriculum (criomosHome.curriculumInstances) whose CLI the bare client runs, on whose socket, and whose context the skills writer follows; null names none.";
    };
  };

  config = lib.mkIf (cfg.enable && cfg.instance != null) {
    home.packages = [ client ];
  };
}
