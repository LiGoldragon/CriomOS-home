# Main's Curriculum, at the place it shares with the stable Flow
# (curriculum.nix). It composes from the context checkouts the earlier
# private Curriculum seeded, and keeps their selector and records; the Home
# declaration selects whether the cohorts track the branch.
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
  context = name: "${state}/${cfg.contextDirectory}/${cfg.contexts.${name}}";
  refresh = pkgs.writeScript "curriculum-pinned-refresh" (
    "#!${pkgs.python3.interpreter} -I\n" + builtins.readFile ./flow-agent-stack-curriculum-refresh.py
  );
  # Curriculum runs its refresh program with no argument and passes it
  # nothing; the selector it refreshes by is given here.
  refreshProgram = pkgs.writeShellScript "curriculum-${data.place}-refresh" ''
    export CURRICULUM_B_REFRESH_DATA=${pkgs.lib.escapeShellArg "${state}/${cfg.selector}"}
    export CURRICULUM_B_REFRESH_SHA=${pkgs.lib.escapeShellArg cfg.selectorSha256}
    export CURRICULUM_B_TRACK_MAIN=${pkgs.lib.escapeShellArg (builtins.toJSON cfg.trackMain)}
    exec ${refresh}
  '';
in
{
  place = data.place;
  package = workspace.binaries cfg.packageName cfg.features;
  psycheRepository = context "psyche";
  mindContext = context "mind";
  fieldContext = context "field";
  # The refresh fast-forwards each checkout's branch; its remote-tracking
  # ref is never moved.
  contextRef = cfg.contextRef;
  inherit refreshProgram;
  rolesFile = "${source}/${cfg.rolesFile}";
  recordsDirectory = "${config.home.homeDirectory}/${cfg.recordsDirectory}";
}
