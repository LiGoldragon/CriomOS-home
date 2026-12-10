{ inputs, pkgs, ... }:
let
  system = pkgs.stdenv.hostPlatform.system;
  ownedAgentPackages = import ../../lib/owned-agent-packages.nix { inherit inputs pkgs; };
  ownedAgentModule = { ... }: { _module.args.ownedAgentPackages = ownedAgentPackages; };
  piModelsModule = ../../modules/home/profiles/min/pi-models.nix;
  codexRemoteControlModule = ../../modules/home/profiles/min/codex-remote-control.nix;
  orchestrate = import ../../fixtures/orchestrate.nix { inherit inputs pkgs; };
  spiritModule = ../../modules/home/profiles/min/spirit.nix;

  remoteHorizon = {
    node = {
      behavesAs.edge = true;
      services = [ ];
      typeIs.largeAiRouter = false;
      behavesAs.largeAi = false;
      criomeDomainName = "edge.invalid";
    };
    exNodes = { };
    users = [ remoteUser ];
  };
  localPersonaHorizon = {
    node = remoteHorizon.node // {
      services = [
        {
          PersonaDevelopment = {
            capabilities = [ ];
          };
        }
      ];
    };
    exNodes = { };
  };
  remoteUser = {
    name = "remote-user";
    size = "Min";
  };
  fakeOrchestrate = {
    orchestrate-nexus = pkgs.writeShellScriptBin "orchestrate-nexus" "exit 0";
    orchestrate-translator = pkgs.symlinkJoin {
      name = "fake-orchestrate-translator";
      paths = map (name: pkgs.writeShellScriptBin name "exit 0") [
        "orchestrate-pair" "orchestrate-translator" "orchestrate" "orchestrate-meta"
      ];
    };
  };
  fakeAgent = {
    packages.${system}.default = pkgs.writeShellScriptBin "agent" "exit 0";
  };
  fakeSpirit = {
    lib.${system}.mkUserServiceArtifacts =
      { stateDirectory }:
      let
        stateScript = pkgs.writeShellScript "fake-spirit-state" "exit 0";
        spiritPackage = pkgs.writeShellScriptBin "spirit" "exit 0";
        judgePackage = pkgs.writeShellScriptBin "spirit-judge" "exit 0";
        judgeConfig = pkgs.runCommand "fake-spirit-judge-config" { } "mkdir -p $out";
        judgeProvider = pkgs.writeShellScriptBin "codex" "exit 0";
      in
      {
        paths = {
          inherit stateDirectory;
          socketPath = "${stateDirectory}/spirit.sock";
          metaSocketPath = "${stateDirectory}/meta-spirit.sock";
          judgeSocketPath = "${stateDirectory}/spirit-judge.sock";
          databasePath = "${stateDirectory}/spirit.sema";
          configurationPath = "spirit.config.rkyv";
        };
        packages = {
          spirit = spiritPackage;
          judge = judgePackage;
          inherit judgeConfig judgeProvider;
        };
        daemonConfiguration = stateScript;
        activateState = stateScript;
        initializeState = stateScript;
        initializeJudgeState = stateScript;
        daemonServiceWrapper = pkgs.writeShellScriptBin "spirit-daemon-service" "exit 0";
        judgeServiceWrapper = pkgs.writeShellScriptBin "spirit-judge-daemon-service" "exit 0";
        commandLineWrapper = spiritPackage;
        metaSpiritCommandLineWrapper = pkgs.writeShellScriptBin "meta-spirit" "exit 0";
      };
  };

  mkHome =
    horizon: extraInputs: modules:
    inputs.home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      extraSpecialArgs = {
        inputs = inputs // extraInputs;
        inherit horizon ownedAgentPackages;
        user = remoteUser;
        hexis = inputs.hexis.packages.${system}.default;
      };
      modules = [
        ownedAgentModule
        ../../modules/home/core-packages.nix
      ]
      ++ modules
      ++ [
        {
          xdg.enable = true;
          home = {
            username = remoteUser.name;
            homeDirectory = "/home/${remoteUser.name}";
            stateVersion = "26.05";
          };
        }
      ];
    };

  remoteConfiguration = mkHome remoteHorizon { } [
    piModelsModule
    codexRemoteControlModule
    orchestrate.module
    { criomosHome.orchestrate = orchestrate.settings fakeOrchestrate; }
    spiritModule
  ];
  orchestrateConfiguration = mkHome remoteHorizon { } [
    orchestrate.module
    { criomosHome.orchestrate = orchestrate.settings fakeOrchestrate; }
  ];
  localSpiritConfiguration = mkHome localPersonaHorizon {
    agent = fakeAgent;
    spirit = fakeSpirit;
  } [ spiritModule ];

  remoteFiles = remoteConfiguration.config.home.file;
  remoteActivation = remoteConfiguration.config.home.activation;
in
assert remoteFiles ? ".pi/agent/SYSTEM.md";
assert remoteFiles ? ".pi-testing/agent/SYSTEM.md";
assert remoteFiles ? ".pi/agent/packages/pi-linkup";
assert remoteFiles ? ".pi-testing/agent/packages/pi-linkup";
assert remoteFiles ? ".pi/agent/packages/pi-subagents";
assert remoteFiles ? ".pi-testing/agent/packages/pi-subagents";
assert !(remoteFiles ? ".pi/agent/intercom/config.json");
assert !(remoteFiles ? ".pi-testing/agent/intercom/config.json");
assert
  builtins.length (
    builtins.filter (name: pkgs.lib.hasPrefix "mergePi" name) (builtins.attrNames remoteActivation)
  ) == 6;
assert !(remoteActivation ? mergePiIntercomConfig);
assert !(remoteActivation ? mergePiTestingIntercomConfig);
assert remoteConfiguration.config.systemd.user.services ? orchestrate-nexus;
assert !(remoteConfiguration.config.systemd.user.services ? codex-remote-control);
assert !(remoteConfiguration.config.systemd.user.services ? spirit-judge);
assert !(remoteConfiguration.config.systemd.user.services ? spirit-daemon);
assert orchestrateConfiguration.config.systemd.user.services ? orchestrate-nexus;
assert
  let cfg = orchestrateConfiguration.config;
  in
  builtins.elem cfg.criomosHome.orchestrate.clients cfg.home.packages
  && cfg.xdg.configFile."nexus/orchestrate.datom".text == "{ ${cfg.criomosHome.orchestrate.place} }
";
assert localSpiritConfiguration.config.systemd.user.services ? spirit-judge;
assert localSpiritConfiguration.config.systemd.user.services ? spirit-daemon;
pkgs.runCommand "bird-home-role-isolation" { } ''
  touch "$out"
''
