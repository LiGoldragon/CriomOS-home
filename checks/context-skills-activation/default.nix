{ pkgs, inputs, ... }:

let
  inherit (pkgs) lib;
  lockSnapshot = pkgs.writeShellScriptBin "orchestrate-locks" "exit 1";
  homeDirectory = "/build/context-skills-home";
  stateHome = "${homeDirectory}/.local/state";
  moduleResult = import ../../modules/home/profiles/min/context-skills.nix {
    inherit lib pkgs inputs;
    config = {
      home.homeDirectory = homeDirectory;
      xdg.stateHome = stateHome;
      criomosHome.curriculum.enable = true;
      criomosHome.orchestrate.lockSnapshot = lockSnapshot;
      criomosHome.contextSkills = {
        enable = true;
        output = "${homeDirectory}/primary";
        sources = map (name: {
          inherit name;
          repository = "${stateHome}/curriculum-context/${name}";
          ref = "refs/remotes/origin/main";
        }) [ "psyche-belief" "mind-belief" "field-belief" ];
        ownership = "${stateHome}/context-skills/owned.json";
        lock = "${stateHome}/context-skills/lock";
        executor = "context-skills";
        preimageMigration = null;
      };
    };
  };
  moduleConfiguration =
    if moduleResult ? config && moduleResult.config ? content then
      moduleResult.config.content
    else if moduleResult ? content then
      moduleResult.content
    else
      moduleResult;
  service = moduleConfiguration.systemd.user.services.context-skills;
  path = moduleConfiguration.systemd.user.paths.context-skills;
  writer = builtins.head moduleConfiguration.home.packages;
  expectedPaths = map (name: "${stateHome}/curriculum-context/${name}/.git/refs/remotes/origin/main") [
    "psyche-belief"
    "mind-belief"
    "field-belief"
  ];
  assertions = [
    {
      condition = service.Service.Type == "oneshot";
      message = "Context skills generation must remain one oneshot effect.";
    }
    {
      condition = service.Service.ExecStart == "${writer}/bin/context-skills-regenerate";
      message = "The service and the installed command must run the same configured writer.";
    }
    {
      condition = service.Install.WantedBy == [ "default.target" ];
      message = "An active Home generation must announce generation through default.target.";
    }
    {
      condition = !(service.Service ? RemainAfterExit);
      message = "The oneshot must return inactive so later ref events can run it again.";
    }
    {
      condition = path.Install.WantedBy == [ "default.target" ];
      message = "The context ref watcher must remain enabled.";
    }
    {
      condition = path.Path.Unit == "context-skills.service";
      message = "Context ref changes must invoke the same generation effect.";
    }
    {
      condition = path.Path.PathChanged == expectedPaths;
      message = "Every projected source ref must be an input event.";
    }
  ];
  failures = builtins.filter (assertion: !assertion.condition) assertions;
in
if failures != [ ] then
  throw (lib.concatMapStringsSep "\n" (assertion: assertion.message) failures)
else
  pkgs.runCommand "context-skills-activation" { } ''
    test -x ${writer}/bin/context-skills-regenerate
    configuration=$(grep -o '/nix/store/[^ ]*-context-skills.json' ${writer}/bin/context-skills-regenerate)
    ${pkgs.jq}/bin/jq -e '
      (.surfaces | sort) == [".agents/skills", ".claude/skills", ".opencode/skills", ".pi/skills"]
      and (.sources | map(.ref) | unique) == ["refs/remotes/origin/main"]
      and .executor == "context-skills"
      and .orchestrateSnapshot == "${lockSnapshot}/bin/orchestrate-locks"
      and (has("orchestrate") | not)
      and (has("preimageMigration") | not)
    ' "$configuration"
    touch "$out"
  ''
