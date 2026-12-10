{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.criomosHome.contextSkills;
  homeDirectory = config.home.homeDirectory;
  regenerate = pkgs.callPackage ../../../../packages/context-skills { };
  # The user's Curriculum (curriculum.nix), whose context the skills follow.
  curriculum = config.criomosHome.curriculum;
  instance = config.criomosHome.curriculumInstances.${curriculum.instance};
  # The one configuration the writer runs with, here and from the command.
  configuration = pkgs.writeText "context-skills.json" (builtins.toJSON ({
    babashka = "${pkgs.babashka}/bin/bb";
    generator = "${regenerate.generator}";
    git = "${pkgs.git}/bin/git";
    lock = cfg.lock;
    output = cfg.output;
    ownership = cfg.ownership;
    surfaces = regenerate.surfaces;
    sources = cfg.sources;
    orchestrateSnapshot = "${config.criomosHome.orchestrate.lockSnapshot}/bin/orchestrate-locks";
    executor = cfg.executor;
    operatorLocks = [ ];
  } // lib.optionalAttrs (cfg.preimageMigration != null) {
    preimageMigration = {
      receipt = "${cfg.preimageMigration.receipt}";
      inherit (cfg.preimageMigration) sha256;
    };
  }));

  writer = pkgs.writeShellApplication {
    name = "context-skills-regenerate";
    runtimeInputs = [ pkgs.coreutils pkgs.python3 ];
    text = ''
      umask 077
      lock=${lib.escapeShellArg cfg.lock}
      ownership=${lib.escapeShellArg cfg.ownership}
      mkdir -p -- "$(dirname -- "$lock")" "$(dirname -- "$ownership")"
      test -e "$lock" || touch -- "$lock"
      test -e "$ownership" || printf '{}\n' > "$ownership"
      exec python3 ${regenerate.reconciler} ${configuration} "$@"
    '';
  };

  sourceType = lib.types.submodule {
    options = {
      name = lib.mkOption {
        type = lib.types.str;
        description = "The source's name, as the preimage receipt names it.";
      };
      repository = lib.mkOption {
        type = lib.types.str;
        description = "The Git repository the source is read from.";
      };
      ref = lib.mkOption {
        type = lib.types.str;
        description = "The ref whose commit is projected.";
      };
    };
  };
in
{
  options.criomosHome.contextSkills = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = curriculum.enable && curriculum.instance != null;
      defaultText = lib.literalExpression "criomosHome.curriculum.enable && criomosHome.curriculum.instance != null";
      description = "Keep explicitly visible belief skills installed in the Primary workspace's harness skill directories, regenerated from main on every change to main.";
    };
    output = lib.mkOption {
      type = lib.types.str;
      default = "${homeDirectory}/primary";
      description = "The workspace whose four skill directories are written.";
    };
    sources = lib.mkOption {
      type = lib.types.listOf sourceType;
      default = lib.optionals (curriculum.instance != null) [
        {
          name = "psyche-belief";
          repository = instance.psychesRepository;
          ref = instance.contextRef;
        }
        {
          name = "mind-belief";
          repository = instance.mindContext;
          ref = instance.contextRef;
        }
        {
          name = "field-belief";
          repository = instance.fieldContext;
          ref = instance.contextRef;
        }
      ];
      defaultText = lib.literalMD "the three context checkouts of the user's Curriculum (`criomosHome.curriculum.instance`), each at its `contextRef`";
      description = "The belief repositories and refs projected; by default the context the user's Curriculum composes from, at the ref it holds that context at.";
    };
    ownership = lib.mkOption {
      type = lib.types.str;
      default = "${config.xdg.stateHome}/context-skills/owned.json";
      description = "The record of the files this writer owns.";
    };
    lock = lib.mkOption {
      type = lib.types.str;
      default = "${config.xdg.stateHome}/context-skills/lock";
      description = "The file the writer holds locked while it writes.";
    };
    executor = lib.mkOption {
      type = lib.types.str;
      default = "context-skills";
      description = "The Flow ID whose Orchestrate locks do not stop the writer; any other lock over a changed file does.";
    };
    preimageMigration = lib.mkOption {
      type = lib.types.nullOr (lib.types.submodule {
        options = {
          receipt = lib.mkOption {
            type = lib.types.path;
            description = "The approved receipt of a hand-cut preimage.";
          };
          sha256 = lib.mkOption {
            type = lib.types.str;
            description = "The receipt's SHA-256.";
          };
        };
      });
      default = null;
      description = "An approved receipt the writer accepts once for drift from its ownership record.";
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = [ writer ];

    systemd.user.services.context-skills = {
      Unit.Description = "Regenerate Primary workspace skills from context main";
      Service = {
        Type = "oneshot";
        ExecStart = "${writer}/bin/context-skills-regenerate";
      };
      Install.WantedBy = [ "default.target" ];
    };

    # A change to the projected ref of any source repository.
    systemd.user.paths.context-skills = {
      Unit.Description = "Watch context main refs";
      Path = {
        PathChanged = map (source: "${source.repository}/.git/${source.ref}") cfg.sources;
        Unit = "context-skills.service";
      };
      Install.WantedBy = [ "default.target" ];
    };
  };
}
