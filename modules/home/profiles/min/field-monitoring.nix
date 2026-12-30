{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
# Field monitoring — the callable version of a job that once ran from a
# hand-made timer on ouranos. Its script comes from a pinned source instead of
# a working copy. It is off unless enabled and has no schedule.
let
  inherit (lib)
    concatStringsSep
    filter
    mkEnableOption
    mkIf
    mkMerge
    mkOption
    types
    ;
  cfg = config.criomosHome.fieldMonitoring;
  homeDirectory = config.home.homeDirectory;

  herdrPackage = config.criomosHome.herdr.package;
  codexPackage = config.criomos.corePackages.codex;

  # Field Luna research comes from field main.
  fieldSource = inputs.field-luna-research-source;

  nodeBin = "${pkgs.nodejs}/bin/node";

  fieldLunaResearchRunner = pkgs.writeShellApplication {
    name = "field-luna-research-run";
    runtimeInputs = [
      pkgs.util-linux
      pkgs.coreutils
      pkgs.nodejs
      herdrPackage
      codexPackage
    ];
    # Behaviour of field/bin/field-luna-research-run: one flock-guarded
    # attempt per state directory, then the pinned research script.
    text = ''
      state_dir=''${XDG_STATE_HOME:-"$HOME/.local/state"}/field-luna-research
      arguments=("$@")
      for ((index=0; index < ''${#arguments[@]}; index++)); do
        if [[ ''${arguments[index]} == --state-dir ]] && (( index + 1 < ''${#arguments[@]} )); then state_dir=''${arguments[index + 1]}; fi
      done
      mkdir -p -- "$state_dir"
      exec 9>"$state_dir/cycle.lock"
      if ! flock -n 9; then
        printf '%s\n' 'another Field Luna research attempt is active' >&2
        exit 1
      fi
      exec ${nodeBin} ${fieldSource}/bin/field-luna-research.mjs "$@"
    '';
  };

  monitorNames = {
    fieldLunaResearch = "field-luna-research";
  };
  enabledUnitNames = lib.concatMap (option: [
    "${monitorNames.${option}}.service"
    "${monitorNames.${option}}.timer"
  ]) (filter (option: cfg.${option}.enable) (builtins.attrNames monitorNames));
in
{
  options.criomosHome.fieldMonitoring = {
    primaryRoot = mkOption {
      type = types.str;
      default = "${homeDirectory}/primary";
      defaultText = lib.literalExpression ''"''${config.home.homeDirectory}/primary"'';
      description = "Primary workspace the monitors observe (data root, never a script source).";
    };
    sourceRevisions = mkOption {
      type = types.attrsOf types.str;
      readOnly = true;
      default = {
        field-luna-research-source = fieldSource.rev;
      };
      description = "Pinned script source revisions carried by the flake inputs of the same names.";
    };

    fieldLunaResearch = {
      enable = mkEnableOption "the bounded read-only Field Luna source research callable service";
    };

  };

  config = mkMerge [
    {
      # A hand-made unit file of a declared name would make Home Manager's
      # link check refuse the generation; name it before that check runs.
      home.activation.fieldMonitoringHandMadeUnits = mkIf (enabledUnitNames != [ ]) (
        lib.hm.dag.entryBefore [ "checkLinkTargets" ] ''
          for unit in ${concatStringsSep " " enabledUnitNames}; do
            unit_path="${config.xdg.configHome}/systemd/user/$unit"
            if [ -e "$unit_path" ] || [ -L "$unit_path" ]; then
              case "$(readlink "$unit_path" 2>/dev/null || true)" in
                /nix/store/*-home-manager-files/*) ;;
                *) warnEcho "field-monitoring: hand-made unit $unit_path is still present; remove it (and its timers.target.wants link) before this declared unit can take its place" ;;
              esac
            fi
          done
        ''
      );
    }

    (mkIf cfg.fieldLunaResearch.enable {
      systemd.user.services.field-luna-research = {
        Unit.Description = "Bounded read-only Field Luna source research";
        Service = {
          Type = "oneshot";
          WorkingDirectory = "${fieldSource}";
          Environment = [ "FIELD_PRIMARY_ROOT=${cfg.primaryRoot}" ];
          ExecStart = "${fieldLunaResearchRunner}/bin/field-luna-research-run --once";
          TimeoutStartSec = "610";
        };
      };
    })
  ];
}
