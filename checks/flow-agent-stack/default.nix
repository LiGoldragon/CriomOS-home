{ inputs, pkgs, ... }:
let
  inherit (pkgs) lib;
  profile = ../../modules/home/profiles/min;
  data = builtins.fromJSON (builtins.readFile (profile + "/flow-agent-stack.json"));
  unit = "flow-nexus-${data.place}";
  oldUnit = "flow-nexus-${lib.removePrefix "v" data.legacyPlace}";
  system = pkgs.stdenv.hostPlatform.system;
  mkHome = import ./fixture.nix { inherit inputs pkgs; };
  stack = mkHome { agentStack = true; };
  basic = mkHome { agentStack = false; };
  homeHerdr = stack.criomosHome.herdr.package;
  plain = builtins.unsafeDiscardStringContext;
  state = "/home/fixture/.local/state/nexus";
  curriculum = stack.criomosHome.curriculumInstances.${data.place};
  curriculumService = stack.systemd.user.services.${curriculum.unit};
  curriculumPre = lib.toList curriculumService.Service.ExecStartPre;
  curriculumPairState = "${state}/${data.place}/${data.curriculum.pair.stateSubdirectory}";
  matrixStoreRoots = import ../../lib/matrix-store-roots.nix { inherit lib pkgs; };
  frontMatterFile = "nexus/${data.place}/${data.curriculum.pair.frontMatterFile}";
  frontMatter = stack.xdg.configFile.${frontMatterFile}.source;
  authoredFrontMatter = profile + "/${data.curriculum.pair.authoredFrontMatter}";
  resolver = pkgs.callPackage ../../packages/curriculum-resolver-deployment { inherit inputs; };
  client = stack.criomosHome.curriculum.client;
  hasResolver = packages: lib.any (package: package.outPath == resolver.outPath) packages;
  sources = stack.criomosHome.contextSkills.sources;
  forwarding = stack.xdg.configFile."user-tmpfiles.d/${data.forwardingTmpfiles}".text;
  legacy =
    import (profile + "/flow-nexus-place.nix")
      {
        version = "0.67.0";
        slug = "0670";
      }
      {
        inherit inputs lib pkgs;
        user = {
          size = "Min";
        };
        config.criomosHome.flow0670 = {
          unit = oldUnit;
          enable = true;
          runDaemon = false;
        };
      };
in
assert !(basic.systemd.user.services ? ${unit});
assert !(basic.systemd.user.services ? context-skills);
assert !(basic.systemd.user.paths ? context-skills);
assert stack.systemd.user.services ? context-skills;
assert basic.systemd.user.packages == [ ];
assert !(stack.systemd.user.services ? ${lib.removeSuffix ".service" data.herdrLogin.unit});
assert builtins.length stack.systemd.user.packages == 1;
assert basic.criomosHome.herdr.extraCodexExecutables == [ ];
assert basic.criomosHome.herdr.onboarding == null;
assert stack.criomosHome.herdr.onboarding == false;
assert
  stack.criomosHome.herdr.extraCodexExecutables == [
    "/fixture/codex-v0670-shared"
    "/fixture/codex-01773-flow-client"
    "/fixture/codex-01774-flow-client"
  ];
assert !(basic.home.file ? ".local/bin/flow");
assert stack.criomosHome.flowCurrent.directory == stack.criomosHome.flowAgentStack.clientDirectory;
assert !legacy.config.content.systemd.user.services.${oldUnit}.condition;
assert
  stack.criomosHome.nexusPlaces.places == [
    data.place
    data.candidatePlace
  ];
assert !(stack.systemd.user.services ? "flow-nexus-${data.candidatePlace}");
assert !(stack.criomosHome.curriculumInstances ? ${data.candidatePlace});
assert !(stack.criomosHome.curriculumInstances ? ${data.previousPlace});
assert !(stack.systemd.user.services ? "flow-nexus-${lib.removePrefix "v" data.previousPlace}");
assert !(stack.systemd.user.services ? ${unit});
assert !legacy.config.content.home.packages.condition;
assert !legacy.config.content.home.activation.flowPlace0670.condition;
assert !(stack.xdg.configFile ? "nexus/flow.datom");
assert !(stack.xdg.configFile ? "nexus/flow-nexus.datom");
assert
  stack.systemd.user.services."herdr-${data.candidatePlace}-server".Install.WantedBy
  == [ data.herdrLogin.target ];
assert lib.hasInfix (plain (
  toString stack.criomosHome.parallelFlow.clients
)) stack.home.activation.flowAgentStackBindings.data;
assert !(lib.hasInfix "flow-old" (stack.programs.zsh.initContent or ""));
assert stack.criomosHome.parallelFlow.enable;
assert lib.hasInfix "date -u +%FT%T.%3NZ" stack.criomosHome.parallelFlow.programs;
assert !(lib.hasInfix "date -u +%FT%TZ" stack.criomosHome.parallelFlow.programs);
assert lib.hasInfix "{ Fable Claude claude-fable-5-2 Native.high 300500 }" stack.criomosHome.parallelFlow.settings;
assert lib.hasInfix "{ Opus Claude claude-opus-5-6 Native.medium 258000 }" stack.criomosHome.parallelFlow.settings;
assert
  stack.systemd.user.targets.${stack.criomosHome.parallelFlow.name}.Install.WantedBy
  == (lib.importJSON (profile + "/flow-parallel.json")).loginWantedBy;
assert
  curriculum.socket
  == "nexus/${data.place}/${data.curriculum.runtimeSubdirectory}/curriculum/curriculum.sock";
assert curriculum.recordsDirectory == "/home/fixture/${data.curriculum.recordsDirectory}";
assert lib.hasSuffix "${data.curriculum.selector}" curriculum.environment.CURRICULUM_B_REFRESH_DATA;
assert curriculum.environment.CURRICULUM_B_REFRESH_SHA == data.curriculum.selectorSha256;
assert data.curriculum.trackMain;
assert curriculum.environment.CURRICULUM_B_TRACK_MAIN == builtins.toJSON data.curriculum.trackMain;
assert builtins.head curriculum.command == "${curriculum.package}/bin/curriculum-pair";
assert lib.elem "${curriculum.package}/bin/curriculum-translator" curriculum.command;
assert
  curriculum.contextEnvironment == {
    CURRICULUM_CONTEXT_LAYOUT = toString data.curriculum.pair.contextLayout;
  };
assert !(stack.systemd.user.services.${curriculum.unit}.Service ? RuntimeDirectory);
assert lib.length curriculumPre == 2;
assert
  lib.last curriculumPre == lib.escapeShellArgs [
    matrixStoreRoots
    "${curriculumPairState}.store-roots"
    "${curriculumPairState}/${data.curriculum.pair.matrixFile}"
    "${curriculumPairState}/${data.curriculum.pair.deploymentFile}"
  ];
assert !(basic.xdg.configFile ? ${frontMatterFile});
assert hasResolver basic.home.packages;
assert !(hasResolver stack.home.packages);
assert lib.elem client stack.home.packages;
assert !(basic.xdg.configFile ? "nexus/curriculum.datom");
assert stack.xdg.configFile."nexus/curriculum.datom".text == "{ main }\n";
assert
  map (entry: entry.repository) sources == [
    curriculum.psychesRepository
    curriculum.mindContext
    curriculum.fieldContext
  ];
assert map (entry: entry.name) sources == map (source: source.name) data.curriculum.skillSources;
assert map (entry: entry.ref) sources == lib.replicate 3 "refs/heads/main";
assert
  stack.systemd.user.paths.context-skills.Path.PathChanged
  == map (entry: "${entry.repository}/.git/${entry.ref}") sources;
assert !(stack.systemd.user.services ? curriculum-nexus);
assert
  forwarding == ''
    L %t/nexus/main/curriculum-translator.sock - - - - %t/nexus/main/curriculum-runtime/curriculum/curriculum-translator.sock
  '';
pkgs.runCommand "flow-agent-stack" { } ''
  # Activate an empty state, then a route left by a previous generation.
  exerciseBindings() {
    local fixture
    fixture=$(mktemp)
    sed "s|${state}|$TMPDIR/nexus|g" ${pkgs.writeText "flow-bindings-fixture" stack.home.activation.flowAgentStackBindings.data} > "$fixture"
    source "$fixture"
  }
  current="$TMPDIR/nexus/${data.place}/current"
  mkdir -p "$(dirname "$current")"
  DRY_RUN=1 exerciseBindings
  test ! -L "$current"
  exerciseBindings
  test "$current" -ef "${stack.criomosHome.parallelFlow.clients}"
  ln -sfnT "${pkgs.coreutils}" "$current"
  exerciseBindings
  test "$current" -ef "${stack.criomosHome.parallelFlow.clients}"
  clientDir=$(awk '$1=="L" {print $NF}' ${
    stack.xdg.configFile."user-tmpfiles.d/${data.personalClients}".source
  })
  for name in ${lib.escapeShellArgs (lib.attrValues data.clients)}; do
    test "$(readlink "$clientDir/$name")" = "${stack.home.homeDirectory}/.local/bin/$name"
  done
  test ! -e "$clientDir/herdr"
  test ! -e "$clientDir/flow-nexus"
  test ! -e "$clientDir/flow-translator"
  units=${builtins.head stack.systemd.user.packages}/share/systemd/user
  test "$units/${data.herdrLogin.unit}" -ef "$units/${data.herdrLogin.target}.wants/${data.herdrLogin.unit}"
  grep -Fx 'ExecStart=${homeHerdr}/bin/herdr server' "$units/${data.herdrLogin.unit}"
  ! grep -q '^Environment=' "$units/${data.herdrLogin.unit}"
  for binary in curriculum-pair curriculum-nexus curriculum-translator curriculum-meta ${data.curriculum.pair.deploymentCompiler}; do
    test -x "${curriculum.package}/bin/$binary"
  done
  test -x "${lib.head curriculumPre}"
  # The Home authors the front matter its Curriculum admits, and the seed that
  # Curriculum starts from names every key of it.
  cmp ${frontMatter} ${authoredFrontMatter}
  seed=$(grep -om1 '/nix/store/[^ ]*-${data.curriculum.pair.deploymentFile}' ${lib.head curriculumPre} | head -1)
  keys=$(sed -n 's/^ *{ \([^ ]*\) .*/\1/p' ${authoredFrontMatter})
  test -n "$keys"
  for key in $keys; do
    grep -aqF -- "$key" "$seed" || { echo "the seed does not name $key"; exit 1; }
  done
  test -x "${client}/bin/curriculum"
  test "$(readlink "${client}/bin/curriculum")" = "${curriculum.package}/bin/curriculum"
  grep -F -- 'exec ${state}/${data.place}/current/bin/flow "$@"' "${stack.criomosHome.flowCurrent.directory}/flow"
  grep -F -- 'exec ${state}/${data.place}/current/bin/flow-meta "$@"' "${stack.criomosHome.flowCurrent.directory}/flow-meta"
  touch "$out"
''
