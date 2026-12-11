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
        (profile + "/flow-current.nix")
        (profile + "/flow-agent-stack.nix")
        ../../modules/home/core-packages.nix
        {
          options.criomosHome = {
            herdrSessions = lib.mkOption { type = lib.types.attrs; };
            herdr = lib.mkOption { type = lib.types.attrs; };
            flowHeartbeat.nexus = lib.mkOption {
              type = lib.types.attrs;
              default = { };
            };
          };
          config = {
            home = {
              username = "fixture";
              homeDirectory = "/home/fixture";
              stateVersion = "26.11";
            };
            criomosHome.herdr.package = homeHerdr;
            criomosHome.herdrSessions.${data.legacyPlace} = {
              unit = "herdr-${data.legacyPlace}";
              package = pkgs.coreutils;
            };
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
  curriculum = stack.criomosHome.curriculum;
  curriculumData = builtins.fromJSON (builtins.readFile (profile + "/curriculum.json"));
  curriculumService = stack.systemd.user.services.${curriculum.unit}.Service;
  curriculumProgram = name: "${curriculum.package}/bin/${curriculumData.programs.${name}}";
  curriculumLink = name: "${curriculumData.settingLinks.directory}/${data.place}/${curriculumData.settingLinks.${name}}";
  curriculumSource = inputs.${data.curriculum.packageInput};
  linkTarget = name: plain (toString stack.xdg.configFile.${name}.source);
  # The user's Curriculum clients: the pair's own, on PATH.
  curriculumClients = packages: lib.findFirst (package: (package.name or "") == "curriculum-clients") null packages;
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
assert !(basic.xdg.configFile ? ${backupTmpfiles});
assert !(basic.home.file ? ".local/bin/flow");
assert !legacy.config.content.systemd.user.services.${oldUnit}.condition;
assert stack.criomosHome.nexusPlaces.places == [ data.place data.candidatePlace ];
assert !(stack.systemd.user.services ? "flow-nexus-${data.candidatePlace}");
assert stack.criomosHome.curriculumInstances == { };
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
assert (svc.Unit.X-SwitchMethod or null) == null;
assert svc.Install.WantedBy == [ "default.target" ];
assert stack.xdg.configFile."nexus/${data.clientSelector}".text == "{ ${data.place} }\n";
assert
  svc.Unit.Wants == [ "${curriculum.unit}.service" ];
assert !(matching "herdr-${data.legacyPlace}.service" svc.Unit.After);
assert matching stack.criomosHome.nexusPlaces.unit svc.Unit.After;
# The user's Curriculum is the pair at the Flow's place, its unit the one
# the Flow wants, started with the place and the admission and nothing else.
assert curriculum.place == data.place;
assert curriculum.unit == "${curriculumData.component}-${data.place}";
assert curriculum.recordsDirectory == "/home/fixture/${data.curriculum.recordsDirectory}";
assert curriculum.contextRef == data.curriculum.contextRef;
assert data.curriculum.trackMain;
assert !(curriculumService ? RuntimeDirectory);
assert !(curriculumService ? StateDirectory);
assert
  lib.concatStringsSep " " (strings curriculumService.ExecStart)
  == plain (lib.concatStringsSep " " [
    (curriculumProgram "pair")
    "'{ «${data.place}» «%t/nexus/${data.place}» «%S/nexus/${data.place}» }'"
    (curriculumProgram "nexus")
    (curriculumProgram "translator")
    "10000 8388608 25 1048576 64"
  ]);
# Its own four sockets are cleared before each start and after each stop,
# and its deployment is in the place's state before each start.
assert matching stack.criomosHome.nexusPlaces.unit stack.systemd.user.services.${curriculum.unit}.Unit.After;
assert lib.hasSuffix " %t/nexus/${data.place}" (builtins.head (strings curriculumService.ExecStartPre));
assert strings curriculumService.ExecStopPost == [ (builtins.head (strings curriculumService.ExecStartPre)) ];
assert
  lib.hasSuffix "-T ${plain curriculum.deployment} %S/nexus/${data.place}/${curriculumData.deploymentFile}"
    (lib.last (strings curriculumService.ExecStartPre));
# The settings name links that outlive a generation, each pointing at this
# generation's program and file.
assert linkTarget (curriculumLink "refreshProgram") == plain (toString curriculum.refreshProgram);
assert linkTarget (curriculumLink "rolesFile") == plain "${curriculumSource}/${data.curriculum.rolesFile}";
assert stack.xdg.configFile.${curriculumData.clientConfiguration}.text == "{ ${data.place} }\n";
assert curriculumClients basic.home.packages == null;
assert curriculumClients stack.home.packages != null;
assert !(basic.systemd.user.services ? ${curriculum.unit});
assert !(stack.systemd.user.services ? curriculum-nexus);
assert
  forwarding == ''
    L %t/nexus/v0670/flow.sock - - - - %t/nexus/main/flow.sock
    L %t/nexus/v0810/flow.sock - - - - %t/nexus/main/flow.sock
    L %t/nexus/v0810/flow-meta.sock - - - - %t/nexus/main/flow-meta.sock
  '';
assert
  stack.criomosHome.flowHeartbeat.nexus.clientDirectory
  == "${state}/${data.place}/current/bin";
pkgs.runCommand "flow-agent-stack" { } ''
  # The settings compile into a deployment, and name the links.
  test -s ${curriculum.deployment}
  grep -Fx -- '[ PsycheRepository.«${state}/v0810-curriculum/context/psyche»' ${curriculum.deployment.settings}
  grep -Fx -- '  RefreshProgram.«/home/fixture/.config/${curriculumLink "refreshProgram"}»' ${curriculum.deployment.settings}
  grep -Fx -- '  RecordsDirectory.«/home/fixture/${data.curriculum.recordsDirectory}»' ${curriculum.deployment.settings}
  grep -Fx -- '  RolesFile.Some.«/home/fixture/.config/${curriculumLink "rolesFile"}»' ${curriculum.deployment.settings}
  test "$(wc -l < ${curriculum.deployment.settings})" = 7
  # The refresh program gives the selector it refreshes by.
  grep -F -- 'CURRICULUM_B_REFRESH_DATA=${state}/v0810-curriculum/${data.curriculum.selector}' ${curriculum.refreshProgram}
  grep -F -- 'CURRICULUM_B_REFRESH_SHA=${data.curriculum.selectorSha256}' ${curriculum.refreshProgram}
  grep -F -- 'CURRICULUM_B_TRACK_MAIN=true' ${curriculum.refreshProgram}
  for client in ${lib.escapeShellArgs curriculumData.programs.clients}; do
    test -x "${curriculumClients stack.home.packages}/bin/$client"
  done
  grep -F -- 'exec ${state}/${data.place}/current/bin/flow "$@"' "${stack.criomosHome.flowCurrent.directory}/flow"
  grep -F -- 'exec ${state}/${data.place}/current/bin/flow-meta "$@"' "${stack.criomosHome.flowCurrent.directory}/flow-meta"
  touch "$out"
''
