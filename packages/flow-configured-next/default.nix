{
  pkgs,
  inputs,
  ...
}:
let
  user = {
    name = "li";
    size = "Min";
  };
  configuration =
    (inputs.home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      extraSpecialArgs = { inherit inputs user; };
      modules = [
        ../../modules/home/core-packages.nix
        ../../modules/home/profiles/min/codex-next.nix
        ../../modules/home/profiles/min/codex-next-candidate.nix
        ../../modules/home/profiles/min/herdr.nix
        {
          home.username = user.name;
          home.homeDirectory = "/home/li";
          home.stateVersion = "26.05";
        }
      ];
    }).config;
  stableClient = configuration.criomosHome.herdr.stableCodexClientPackage;
  next = configuration.criomosHome.codexNextCandidate;
  nextHome = "/home/li/.codex-next-${next.hash}";
in
inputs.flow-configured.lib.${pkgs.stdenv.hostPlatform.system}.mkFlowPackage {
  defaultConfiguration = {
    sourceRoot = "/home/li/primary";
    runtimeDirectory = "/run/user/1001/flow40-rt";
    stableCodex = {
      clientPath = "${stableClient}/bin/codex-stable-flow-client";
      home = "/home/li/.codex-next";
      controlSocketPath = "/home/li/.codex-next/app-server-control/app-server-control.sock";
      roster = [
        "gpt-5.6-sol"
        "gpt-5.6-luna"
      ];
    };
    nextCodex = {
      clientPath = "${next.clientPackage}/bin/codex-next-flow-client";
      home = nextHome;
      controlSocketPath = "${nextHome}/app-server-control/app-server-control.sock";
      roster = [
        "gpt-6.1-sol"
        "gpt-6-sol"
        "gpt-6-luna"
        "gpt-6-astra"
      ];
    };
    harnessProfiles = [
      {
        harnessKind = "Claude";
        commandSigils = [
          "/"
          "!"
          "#"
        ];
        interruptKeys = [
          "esc"
          "esc"
        ];
        submitKeys = [ "enter" ];
      }
      {
        harnessKind = "Codex";
        commandSigils = [
          "/"
          "!"
        ];
        interruptKeys = [ "esc" ];
        submitKeys = [ ];
      }
    ];
    metaAspects = [ "Psyche" ];
  };
}
