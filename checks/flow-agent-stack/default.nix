{ inputs, pkgs, ... }:
let
  inherit (pkgs) lib;
  profile = ../../modules/home/profiles/min;
  data = builtins.fromJSON (builtins.readFile (profile + "/flow-agent-stack.json"));
  unit = "flow-nexus-${lib.removePrefix "v" data.place}";
  oldUnit = "flow-nexus-${lib.removePrefix "v" data.legacyPlace}";
  system = pkgs.stdenv.hostPlatform.system;
  runtime = inputs.${data.source}.packages.${system}.default;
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
        (profile + "/flow-agent-stack.nix")
        ../../modules/home/core-packages.nix
        {
          options.criomosHome = {
            herdrSessions = lib.mkOption { type = lib.types.attrs; };
            curriculumInstances = lib.mkOption { type = lib.types.attrs; };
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
            criomosHome.herdrSessions.${data.legacyPlace} = {
              unit = "herdr-${data.legacyPlace}";
              package = pkgs.coreutils;
            };
            criomosHome.curriculumInstances.${data.legacyPlace}.unit = "curriculum-${data.legacyPlace}";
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
  pre = strings svc.Service.ExecStartPre;
  backupDeclaration = "nexus-${data.place}/nexus/${data.place}/${data.storeBackup.declaration}";
  backupDirectory = "/home/fixture/.local/state/nexus/${data.place}/${data.storeBackup.directory}";
  backupTmpfiles = "user-tmpfiles.d/${data.storeBackup.tmpfiles}";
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
assert !(basic.xdg.configFile ? ${backupDeclaration});
assert !(basic.xdg.configFile ? ${backupTmpfiles});
assert !legacy.config.content.systemd.user.services.${oldUnit}.condition;
assert lib.hasSuffix (plain "${runtime}/bin/flow-nexus-daemon ${data.place}") start;
assert lib.hasInfix "XDG_RUNTIME_DIR=%t/nexus/${data.place}" start;
assert lib.hasInfix "HOME=/home/fixture/.local/state/nexus/${data.place}/${data.executionHome}"
  start;
assert lib.any
  (lib.hasSuffix "-f /home/fixture/.local/state/nexus/${data.place}/${data.matrixFile}")
  pre;
assert lib.any
  (lib.hasSuffix "! -L /home/fixture/.local/state/nexus/${data.place}/${data.matrixFile}")
  pre;
assert builtins.length pre == 2;
assert builtins.elem backupDirectory stack.criomosHome.ownedDirectories.absolute;
assert stack.xdg.configFile.${backupDeclaration}.text == "«${backupDirectory}»\n";
assert stack.xdg.configFile.${backupTmpfiles}.text == "d ${backupDirectory} 0700 - - -\n";
assert (svc.Unit.X-SwitchMethod or null) == null;
assert svc.Install.WantedBy == [ "default.target" ];
assert !(stack.systemd.user.services ? "curriculum-${data.place}");
assert
  stack.home.file.flowAgentStackCurriculumRecords.target
  == ".local/state/${data.curriculum.stateSubdirectory}/${data.curriculum.launchEnvironment}";
assert
  stack.home.file.flowAgentStackCurriculumRecords.text
  == "CURRICULUM_RECORDS_DIR=/home/fixture/${data.curriculum.recordsDirectory}\n";
assert
  svc.Unit.Wants == [
    "herdr-${data.legacyPlace}.service"
    "curriculum-${data.legacyPlace}.service"
  ];
assert
  stack.xdg.configFile."user-tmpfiles.d/flow-agent-stack-forward.conf".text
  == "L %t/nexus/${data.legacyPlace}/${data.ordinarySocket} - - - - %t/nexus/${data.place}/${data.ordinarySocket}\n";
assert
  stack.criomosHome.flowHeartbeat.nexus.clientDirectory
  == "/home/fixture/.local/state/nexus/${data.place}/current/bin";
pkgs.runCommand "flow-agent-stack" { } ''
  touch "$out"
''
