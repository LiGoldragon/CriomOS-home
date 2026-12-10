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
  state = "${config.xdg.stateHome}/${cfg.previousStateSubdirectory}";
  home = "${state}/${cfg.executionHome}";
  context = name: "${state}/${cfg.contextDirectory}/${cfg.contexts.${name}}";
  refresh = pkgs.writeScript "curriculum-pinned-refresh" (
    "#!${pkgs.python3.interpreter} -I\n" + builtins.readFile ./flow-agent-stack-curriculum-refresh.py
  );
in
{
  package = workspace.binaries cfg.packageName cfg.features;
  runtimeHome = "nexus/${data.place}/${cfg.runtimeSubdirectory}";
  psychesRepository = context "psyche";
  mindContext = context "mind";
  fieldContext = context "field";
  # The refresh fast-forwards each checkout's branch; its remote-tracking
  # ref is never moved.
  contextRef = cfg.contextRef;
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
