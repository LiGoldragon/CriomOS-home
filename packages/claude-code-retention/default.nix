{ pkgs, inputs, ... }:
let
  inherit (pkgs) lib;
  name = "claude-code-retention";
  policy = builtins.fromJSON (builtins.readFile ./policy.json);
  hexis = inputs.hexis.packages.${pkgs.stdenv.hostPlatform.system}.default;
  merge =
    days:
    inputs.hexis.lib.mkManagedConfig {
      inherit pkgs hexis;
      inherit (inputs.home-manager) lib;
      file = "$HOME/${policy.settingsFile}";
      declared.cleanupPeriodDays = days;
      modes."/cleanupPeriodDays" = "always";
    };
  cases = lib.mapAttrsToList (account: days: ''
    ${lib.escapeShellArg account})
      ${(merge days).data}
      ;;
  '') policy.accounts;
in
(pkgs.writeShellScriptBin name ''
  set -eu
  DRY_RUN_CMD=
  case "$(${lib.getExe' pkgs.coreutils "id"} -un)" in
  ${lib.concatStringsSep "\n" cases}
  esac
'').overrideAttrs (_: {
  meta.mainProgram = name;
  passthru.accounts = builtins.attrNames policy.accounts;
})
