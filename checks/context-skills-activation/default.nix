{ pkgs, ... }:

let
  inherit (pkgs) lib;
  lockSnapshot = pkgs.writeShellScriptBin "orchestrate-locks" "exit 1";
  homeDirectory = "/build/context-skills-home";
  stateHome = "${homeDirectory}/.local/state";
  contextRoot = "${stateHome}/nexus/fixture-curriculum/context";
  contextRef = "refs/heads/main";
  # The user's Curriculum, as curriculum.nix names it and an instance
  # declares its context.
  fixture = instance: contextSkills: {
    home.homeDirectory = homeDirectory;
    xdg.stateHome = stateHome;
    criomosHome.curriculum = {
      enable = true;
      inherit instance;
    };
    criomosHome.curriculumInstances.fixture = {
      psychesRepository = "${contextRoot}/psyche";
      mindContext = "${contextRoot}/mind";
      fieldContext = "${contextRoot}/field";
      inherit contextRef;
    };
    criomosHome.orchestrate.lockSnapshot = lockSnapshot;
    criomosHome.contextSkills = contextSkills;
  };
  evaluate =
    instance: contextSkills:
    import ../../modules/home/profiles/min/context-skills.nix {
      inherit lib pkgs;
      config = fixture instance contextSkills;
    };
  defaults = (evaluate "fixture" { }).options.criomosHome.contextSkills;
  noCurriculum = (evaluate null { }).options.criomosHome.contextSkills;
  moduleResult = evaluate "fixture" {
    enable = defaults.enable.default;
    output = "${homeDirectory}/primary";
    sources = defaults.sources.default;
    ownership = "${stateHome}/context-skills/owned.json";
    lock = "${stateHome}/context-skills/lock";
    executor = "context-skills";
    preimageMigration = null;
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
  expectedPaths = map (name: "${contextRoot}/${name}/.git/${contextRef}") [
    "psyche"
    "mind"
    "field"
  ];
  assertions = [
    {
      condition = defaults.enable.default && !noCurriculum.enable.default;
      message = "The writer runs exactly when the user's Curriculum is named.";
    }
    {
      condition = map (source: source.name) defaults.sources.default == [
        "psyche-belief"
        "mind-belief"
        "field-belief"
      ];
      message = "The sources keep the names the preimage receipt binds.";
    }
    {
      condition = noCurriculum.sources.default == [ ];
      message = "Without the user's Curriculum there is no source.";
    }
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
      and (.sources | map(.ref) | unique) == ["${contextRef}"]
      and .executor == "context-skills"
      and .orchestrateSnapshot == "${lockSnapshot}/bin/orchestrate-locks"
      and (has("orchestrate") | not)
      and (has("preimageMigration") | not)
    ' "$configuration"
    touch "$out"
  ''
