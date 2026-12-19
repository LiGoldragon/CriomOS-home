{ inputs, pkgs, ... }:
let
  inherit (pkgs) lib;
  profile = ../../modules/home/profiles/min;
  data = builtins.fromJSON (builtins.readFile (profile + "/flow-agent-stack.json"));
  unit = "flow-nexus-${data.place}";
  oldUnit = "flow-nexus-${lib.removePrefix "v" data.legacyPlace}";
  system = pkgs.stdenv.hostPlatform.system;
  runtime = inputs.${data.source}.packages.${system}.default;
  homeHerdr = pkgs.writeShellScriptBin "herdr" "exit 0";
  mkHome =
    capabilities:
    (inputs.home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      extraSpecialArgs = {
        inherit inputs;
        user = {
          inherit capabilities;
          name = "fixture";
          size = "Min";
        };
      };
      modules = [
        (profile + "/isolated-roots.nix")
        (profile + "/nexus-places.nix")
        (profile + "/curriculum-instances.nix")
        (profile + "/curriculum.nix")
        (profile + "/context-skills.nix")
        (profile + "/flow-current.nix")
        (profile + "/flow-agent-stack.nix")
        ../../modules/home/core-packages.nix
        {
          options.criomosHome = {
            flow0670.compatibilityHerdrPackage = lib.mkOption { type = lib.types.package; };
            herdr.package = lib.mkOption { type = lib.types.package; };
            herdr.extraCodexExecutables = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              default = [ ];
            };
            herdr.onboarding = lib.mkOption {
              type = lib.types.nullOr lib.types.bool;
              default = null;
            };
            flow0670.nexusConfiguration.codexEndpoints.next.clientPath = lib.mkOption {
              type = lib.types.str;
              default = "/fixture/codex-v0670-shared";
            };
            codexSharedLanes.clientExecutables = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              default = [ "/fixture/codex-01773-flow-client" "/fixture/codex-01774-flow-client" ];
            };
            flowHeartbeat.nexus = lib.mkOption {
              type = lib.types.attrs;
              default = { };
            };
            orchestrate.lockSnapshot = lib.mkOption {
              type = lib.types.package;
              default = pkgs.coreutils;
            };
          };
          config = {
            home = {
              username = "fixture";
              homeDirectory = "/home/fixture";
              stateVersion = "26.11";
            };
            criomosHome.flow0670.compatibilityHerdrPackage = pkgs.coreutils;
            criomosHome.herdr.package = homeHerdr;
          };
        }
      ];
    }).config;
  stack = mkHome [ data.capability ];
  basic = mkHome [ ];
  svc = stack.systemd.user.services.${unit};
  plain = builtins.unsafeDiscardStringContext;
  strings = value: map plain (if builtins.isList value then value else [ value ]);
  start = lib.concatStringsSep " " (strings svc.Service.ExecStart);
  environment = strings svc.Service.Environment;
  state = "/home/fixture/.local/state/nexus";
  previous = "${state}/${data.previousPlace}";
  pre = strings svc.Service.ExecStartPre;
  curriculum = stack.criomosHome.curriculumInstances.${data.place};
  curriculumService = stack.systemd.user.services.${curriculum.unit};
  curriculumPre = lib.toList curriculumService.Service.ExecStartPre;
  curriculumPairState = "${state}/${data.place}/${data.curriculum.pair.stateSubdirectory}";
  matrixStoreRoots = import ../../lib/matrix-store-roots.nix { inherit lib pkgs; };
  frontMatterFile = "nexus/${data.place}/${data.curriculum.pair.frontMatterFile}";
  frontMatter = stack.xdg.configFile.${frontMatterFile}.source;
  curriculumSource = inputs.${data.curriculum.packageInput};
  resolver = pkgs.callPackage ../../packages/curriculum-resolver-deployment { inherit inputs; };
  client = stack.criomosHome.curriculum.client;
  hasResolver = packages: lib.any (package: package.outPath == resolver.outPath) packages;
  sources = stack.criomosHome.contextSkills.sources;
  expectedBackups = "${previous}/${data.storeBackup.directory}";
  backupTmpfiles = "user-tmpfiles.d/${data.storeBackup.tmpfiles}";
  runtimeUnitOptions = builtins.attrNames svc.Service;
  matching = builtins.elem;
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
assert basic.systemd.user.packages == [ ];
assert !(stack.systemd.user.services ? ${lib.removeSuffix ".service" data.herdrLogin.unit});
assert builtins.length stack.systemd.user.packages == 1;
assert basic.criomosHome.herdr.extraCodexExecutables == [ ];
assert basic.criomosHome.herdr.onboarding == null;
assert stack.criomosHome.herdr.onboarding == false;
assert stack.criomosHome.herdr.extraCodexExecutables == [
  "/fixture/codex-v0670-shared"
  "/fixture/codex-01773-flow-client"
  "/fixture/codex-01774-flow-client"
];
assert !(basic.xdg.configFile ? ${backupTmpfiles});
assert !(basic.home.file ? ".local/bin/flow");
assert !legacy.config.content.systemd.user.services.${oldUnit}.condition;
assert stack.criomosHome.nexusPlaces.places == [ data.place data.candidatePlace ];
assert !(stack.systemd.user.services ? "flow-nexus-${data.candidatePlace}");
assert !(stack.criomosHome.curriculumInstances ? ${data.candidatePlace});
assert !(stack.criomosHome.curriculumInstances ? ${data.previousPlace});
assert !(stack.systemd.user.services ? "flow-nexus-${lib.removePrefix "v" data.previousPlace}");
assert !(lib.any (key: lib.hasPrefix "RuntimeDirectory" key) runtimeUnitOptions);
assert lib.hasSuffix (plain "${runtime}/bin/flow-nexus-daemon ${data.place}") start;
# li's ordinary environment (ggkt): no env -i, no execution-home HOME, no
# configuration roots; Flow's two roots and Home's Herdr first on PATH.
assert !(lib.hasInfix " -i " start);
assert !(lib.hasInfix "HOME=" start);
assert !(lib.hasInfix "CLAUDE_CONFIG_DIR" start);
assert lib.hasInfix (plain "PATH=${homeHerdr}/bin:\${PATH} ") start;
assert
  environment == [
    "XDG_STATE_HOME=${state}/${data.place}"
    "XDG_RUNTIME_DIR=%t/nexus/${data.place}"
  ];
assert lib.any (lib.hasSuffix "-f ${state}/${data.place}/${data.matrixFile}") pre;
assert lib.any (lib.hasSuffix "! -L ${state}/${data.place}/${data.matrixFile}") pre;
assert builtins.length pre == 2;
assert matching expectedBackups stack.criomosHome.ownedDirectories.absolute;
assert !(matching "${state}/${data.place}/${data.storeBackup.directory}" stack.criomosHome.ownedDirectories.absolute);
assert stack.xdg.configFile.${backupTmpfiles}.text == "d ${expectedBackups} 0700 - - -\n";
assert lib.hasInfix (lib.escapeShellArg expectedBackups) stack.home.activation.flowAgentStackBindings.data;
assert (svc.Unit.X-SwitchMethod or null) == "keep-old";
assert svc.Install.WantedBy == [ "default.target" ];
assert stack.xdg.configFile."nexus/${data.clientSelector}".text == "{ ${data.place} }\n";
assert
  svc.Unit.Wants == [ "${curriculum.unit}.service" ];
assert !(matching "herdr-${data.legacyPlace}.service" svc.Unit.After);
assert matching stack.criomosHome.nexusPlaces.unit svc.Unit.After;
assert curriculum.socket == "nexus/${data.place}/${data.curriculum.runtimeSubdirectory}/curriculum/curriculum.sock";
assert curriculum.recordsDirectory == "/home/fixture/${data.curriculum.recordsDirectory}";
assert lib.hasSuffix "${data.curriculum.selector}" curriculum.environment.CURRICULUM_B_REFRESH_DATA;
assert curriculum.environment.CURRICULUM_B_REFRESH_SHA == data.curriculum.selectorSha256;
assert data.curriculum.trackMain;
assert curriculum.environment.CURRICULUM_B_TRACK_MAIN == builtins.toJSON data.curriculum.trackMain;
assert builtins.head curriculum.command == "${curriculum.package}/bin/curriculum-pair";
assert lib.elem "${curriculum.package}/bin/curriculum-translator" curriculum.command;
assert curriculum.contextEnvironment == {
  CURRICULUM_CONTEXT_LAYOUT = toString data.curriculum.pair.contextLayout;
};
assert !(stack.systemd.user.services.${curriculum.unit}.Service ? RuntimeDirectory);
assert lib.length curriculumPre == 2;
assert lib.last curriculumPre == lib.escapeShellArgs [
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
assert map (entry: entry.repository) sources == [
  curriculum.psychesRepository
  curriculum.mindContext
  curriculum.fieldContext
];
assert map (entry: entry.name) sources == map (source: source.name) data.curriculum.skillSources;
assert map (entry: entry.ref) sources == lib.replicate 3 "refs/heads/main";
assert stack.systemd.user.paths.context-skills.Path.PathChanged
  == map (entry: "${entry.repository}/.git/${entry.ref}") sources;
assert !(stack.systemd.user.services ? curriculum-nexus);
assert
  forwarding == ''
    L %t/nexus/v0670/flow.sock - - - - %t/nexus/main/flow.sock
    L %t/nexus/v0810/flow.sock - - - - %t/nexus/main/flow.sock
    L %t/nexus/v0810/flow-meta.sock - - - - %t/nexus/main/flow-meta.sock
    L %t/nexus/main/curriculum-translator.sock - - - - %t/nexus/main/curriculum-runtime/curriculum/curriculum-translator.sock
  '';
assert
  stack.criomosHome.flowHeartbeat.nexus.clientDirectory
  == "${state}/${data.place}/current/bin";
pkgs.runCommand "flow-agent-stack" { } ''
  units=${builtins.head stack.systemd.user.packages}/share/systemd/user
  test "$units/${data.herdrLogin.unit}" -ef "$units/${data.herdrLogin.target}.wants/${data.herdrLogin.unit}"
  grep -Fx 'ExecStart=${homeHerdr}/bin/herdr server' "$units/${data.herdrLogin.unit}"
  ! grep -q '^Environment=' "$units/${data.herdrLogin.unit}"
  for binary in curriculum-pair curriculum-nexus curriculum-translator curriculum-meta ${data.curriculum.pair.deploymentCompiler}; do
    test -x "${curriculum.package}/bin/$binary"
  done
  test -x "${lib.head curriculumPre}"
  cmp ${frontMatter} ${curriculumSource.outPath}/${data.curriculum.pair.authoredFrontMatter}
  test -x "${client}/bin/curriculum"
  test "$(readlink "${client}/bin/curriculum")" = "${curriculum.package}/bin/curriculum"
  grep -F -- 'exec ${state}/${data.place}/current/bin/flow "$@"' "${stack.criomosHome.flowCurrent.directory}/flow"
  grep -F -- 'exec ${state}/${data.place}/current/bin/flow-meta "$@"' "${stack.criomosHome.flowCurrent.directory}/flow-meta"
  touch "$out"
''
