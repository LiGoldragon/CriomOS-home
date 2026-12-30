{ inputs, pkgs, ... }:
# A Field monitor evaluates to no service by default and to a callable
# service, without a schedule, when enabled.
let
  inherit (pkgs) lib;
  lockSnapshot = pkgs.writeShellScriptBin "orchestrate-locks" "exit 1";
  # Regex-based string predicates refuse store-path context; compare text only.
  plain = builtins.unsafeDiscardStringContext;
  hasInfix = infix: text: lib.hasInfix (plain infix) (plain text);
  hasSuffix = suffix: text: lib.hasSuffix (plain suffix) (plain text);
  # Home Manager stores unit values as lists; read single values as text.
  text = value: if builtins.isList value then lib.concatStringsSep " " (map toString value) else toString value;
  homeDirectory = "/home/field-monitoring-check";
  mkHome =
    extraModule:
    inputs.home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      extraSpecialArgs = {
        inherit inputs;
        user = {
          capabilities = [ ];
          size = "Min";
          useColemak = false;
          hasPublicKey = false;
          gitSigningKey = "";
          matrixId = "";
          isMultimediaDev = false;
          emailAddress = "field-monitoring-check@example.invalid";
          githubId = "field-monitoring-check";
          name = "field-monitoring-check";
          publicKeys = [ ];
        };
        horizon.node = {
          name = "field-monitoring-check";
          machine.architecture = "x86_64";
        };
        hexis = inputs.hexis.packages.${pkgs.stdenv.hostPlatform.system}.default;
        rustToolchain = pkgs.rustc;
      };
      modules = [
        ../../modules/home/core-packages.nix
        ../../modules/home/profiles/min/default.nix
        ../../modules/home/profiles/min/field-monitoring.nix
        {
          options.criomosHome.orchestrate.lockSnapshot = lib.mkOption {
            type = lib.types.package;
            default = lockSnapshot;
          };
        }
        {
          home = {
            username = "field-monitoring-check";
            inherit homeDirectory;
            stateVersion = "26.11";
          };
        }
        extraModule
      ];
    };

  monitors = [
    "field-luna-research"
  ];

  off = (mkHome { }).config;
  on =
    (mkHome {
      criomosHome.fieldMonitoring.fieldLunaResearch.enable = true;
    }).config;

  services = on.systemd.user.services;
  timers = on.systemd.user.timers;
  primaryRoot = "${homeDirectory}/primary";
  lunaRunner = lib.head (lib.splitString " " (text services.field-luna-research.Service.ExecStart));

  checks = [
    # Default off: no unit of any monitor or hand-made-unit warning.
    {
      ok = lib.all (name: !(off.systemd.user.services ? ${name}) && !(off.systemd.user.timers ? ${name})) monitors;
      msg = "a Field monitor is declared while its enable option is off";
    }
    {
      ok = !(off.home.activation ? fieldMonitoringHandMadeUnits) || off.home.activation.fieldMonitoringHandMadeUnits == { };
      msg = "hand-made-unit warning present with every monitor off";
    }
    {
      ok = lib.all (name: services ? ${name} && !(timers ? ${name})) monitors;
      msg = "an enabled monitor is missing its callable service or still has a timer";
    }
    # field-luna-research
    {
      ok =
        hasSuffix "/bin/field-luna-research-run --once" (text services.field-luna-research.Service.ExecStart)
        && (text services.field-luna-research.Service.Environment) == "FIELD_PRIMARY_ROOT=${primaryRoot}"
        && (text services.field-luna-research.Service.TimeoutStartSec) == "610";
      msg = "field-luna-research callable service contents differ";
    }
    {
      ok = on.home.activation ? fieldMonitoringHandMadeUnits && hasInfix "field-luna-research.timer" on.home.activation.fieldMonitoringHandMadeUnits.data;
      msg = "hand-made-unit warning missing while monitors are enabled";
    }
  ];
  failures = lib.filter (check: !check.ok) checks;
in
if failures != [ ] then
  throw (lib.concatMapStringsSep "\n" (check: check.msg) failures)
else
  pkgs.runCommand "field-monitoring" { } ''
    set -eu
    # The pinned source carries the script the unit runs.
    test -f ${inputs.field-luna-research-source}/bin/field-luna-research.mjs
    # The Luna runner keeps the flock guard and runs the pinned script.
    grep -q "flock -n 9" ${lunaRunner}
    grep -q "${inputs.field-luna-research-source}/bin/field-luna-research.mjs" ${lunaRunner}
    touch $out
  ''
