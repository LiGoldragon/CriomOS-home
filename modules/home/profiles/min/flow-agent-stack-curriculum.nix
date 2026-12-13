# Main has its own service and socket. It keeps the seeded selector and
# records; the Home declaration selects whether the cohorts track the branch.
{
  config,
  data,
  inputs,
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
  instance = config.criomosHome.curriculumInstances.${data.place};
  pairRuntime = "%t/${builtins.dirOf instance.socket}";
  pairState = "${config.xdg.stateHome}/nexus/${data.place}/${pair.stateSubdirectory}";
  state = "${config.xdg.stateHome}/${cfg.previousStateSubdirectory}";
  home = "${state}/${cfg.executionHome}";
  context = name: "${state}/${cfg.contextDirectory}/${cfg.contexts.${name}}";
  refresh = pkgs.writeScript "curriculum-pinned-refresh" (
    "#!${pkgs.python3.interpreter} -I\n" + builtins.readFile ./flow-agent-stack-curriculum-refresh.py
  );
in
{
  inherit package;
  command = [
    "${package}/bin/curriculum-pair"
    (builtins.toJSON "{ ${data.place} ${pairRuntime} ${pairState} }")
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
}
