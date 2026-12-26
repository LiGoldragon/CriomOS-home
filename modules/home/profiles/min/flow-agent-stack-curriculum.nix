# Main has its own service and socket. It keeps the seeded selector and
# records; the Home declaration selects whether the cohorts track the branch.
{
  config,
  data,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  cfg = data.curriculum;
  system = pkgs.stdenv.hostPlatform.system;
  source = inputs.${cfg.packageInput};
  workspace = source.inputs.base.lib.workspace.${system} {
    cargoNix = source.outPath + "/Cargo.nix";
  };
  package = workspace.binaries cfg.packageName cfg.features;
  inherit (cfg) pair;
  configured = config.criomosHome.curriculumInstances.${data.place};
  pairRuntime = "%t/${builtins.dirOf configured.socket}";
  pairState = "${config.xdg.stateHome}/nexus/${data.place}/${pair.stateSubdirectory}";
  state = "${config.xdg.stateHome}/${cfg.previousStateSubdirectory}";
  home = "${state}/${cfg.executionHome}";
  context = name: "${state}/${cfg.contextDirectory}/${cfg.contexts.${name}}";
  refresh = pkgs.writeScript "curriculum-pinned-refresh" (
    "#!${pkgs.python3.interpreter} -I\n" + builtins.readFile ./flow-agent-stack-curriculum-refresh.py
  );
  authoredFrontMatter = source.outPath + "/${pair.authoredFrontMatter}";
  authoredKinds = source.outPath + "/${pair.authoredKinds}";
  authoredLegacyHarnessVisibility = source.outPath + "/${pair.authoredLegacyHarnessVisibility}";
  datomString = import ../../../../lib/datom-string-shell.nix;
  launch = pkgs.writeShellScript "launch-curriculum-main-pair" ''
    set -eu
    ${datomString}
    runtime=$1
    state=$2
    shift 2
    exec ${package}/bin/curriculum-pair "{ ${data.place} $(datom_string "$runtime") $(datom_string "$state") }" "$@"
  '';
  deployment = pkgs.runCommand pair.deploymentFile { } ''
    ${datomString}
    {
      printf '[\n'
      printf 'PsycheRepository.%s\n' "$(datom_string ${q instance.psychesRepository})"
      printf 'MindContext.%s\n' "$(datom_string ${q instance.mindContext})"
      printf 'FieldContext.%s\n' "$(datom_string ${q instance.fieldContext})"
      printf 'RefreshProgram.%s\n' "$(datom_string ${q instance.refreshProgram})"
      printf 'RecordsDirectory.%s\n' "$(datom_string ${q instance.recordsDirectory})"
      printf 'RolesFile.Some.%s\n' "$(datom_string ${q instance.rolesFile})"
      ${core}/cat ${authoredFrontMatter} ${authoredKinds} ${authoredLegacyHarnessVisibility}
      printf '\n]\n'
    } | ${lib.getExe' package pair.deploymentCompiler} > "$out"
  '';
  core = "${pkgs.coreutils}/bin";
  q = lib.escapeShellArg;
  # The pair takes deployment only on first use. An existing Matrix and
  # its deployment belong to the instance, not to Home's link generation.
  seedDeployment = pkgs.writeShellScript "seed-curriculum-main-deployment" ''
    set -eu
    matrix=${q "${pairState}/${pair.matrixFile}"}
    target=${q "${pairState}/${pair.deploymentFile}"}
    if [ -e "$matrix" ] || [ -L "$matrix" ]; then
      exit 0
    fi
    if [ -L "$target" ] && [ "$(${core}/readlink -- "$target")" = ${q (toString deployment)} ]; then
      exit 0
    fi
    ${core}/mkdir -m 0700 -p -- ${q pairState}
    exec ${core}/ln -sT -- ${q (toString deployment)} "$target"
  '';
  # The Matrix outlives this Home generation, so the store paths it and its
  # seed name (RefreshProgram, RolesFile) are rooted beside it.
  rootStorePaths = lib.escapeShellArgs [
    (import ../../../../lib/matrix-store-roots.nix { inherit lib pkgs; })
    "${pairState}.store-roots"
    "${pairState}/${pair.matrixFile}"
    "${pairState}/${pair.deploymentFile}"
  ];
  instance = {
    inherit package;
    command = [
      "${launch}"
      (builtins.toJSON pairRuntime)
      (builtins.toJSON pairState)
      "${package}/bin/curriculum-nexus"
      "${package}/bin/curriculum-translator"
      (toString pair.frameDeadlineMilliseconds)
      (toString pair.frameCapacityBytes)
      (toString pair.retryDelayMilliseconds)
      (toString pair.textNodeLimit)
      (toString pair.textDepthLimit)
    ];
    contextEnvironment.CURRICULUM_CONTEXT_LAYOUT = toString pair.contextLayout;
    runtimeHome = "nexus/${data.place}/${cfg.runtimeSubdirectory}";
    psychesRepository = context "psyche";
    mindContext = context "mind";
    fieldContext = context "field";
    refreshProgram = "${refresh}";
    rolesFile = "${inputs.${cfg.rolesInput}}/${cfg.rolesFile}";
    recordsDirectory = "${config.home.homeDirectory}/${cfg.recordsDirectory}";
    workingDirectory = home;
    environment = {
      HOME = home;
      XDG_CONFIG_HOME = state;
      XDG_STATE_HOME = state;
      CURRICULUM_B_REFRESH_DATA = "${state}/${cfg.selector}";
      CURRICULUM_B_REFRESH_SHA = cfg.selectorSha256;
      CURRICULUM_B_TRACK_MAIN = builtins.toJSON cfg.trackMain;
    };
  };
in
{
  inherit
    instance
    authoredFrontMatter
    seedDeployment
    rootStorePaths
    ;
}
