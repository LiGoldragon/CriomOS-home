{ inputs, pkgs }:
let
  system = pkgs.stdenv.hostPlatform.system;
  module = ../modules/home/profiles/min/orchestrate.nix;
  settings = packages: rec {
    place = "orchestrate-check";
    stateDirectory = "orchestrate-next/${place}";
    clientRuntimeDirectory = "/build/orchestrate-check-runtime";
    deploymentFile = toString (pkgs.writeText "orchestrate-check-seed.datom" "{ 100000 64 }");
    nexusPackage = packages.orchestrate-nexus;
    translatorPackage = packages.orchestrate-translator;
    launch = {
      deadlineMilliseconds = 70000;
      frameCapacityBytes = 8388608;
      retryMilliseconds = 25;
      metaNodes = 16;
      metaDepth = 4;
    };
    restart = { delay = "250ms"; startLimitInterval = "10s"; startLimitBurst = 2; };
  };
  configuration = inputs.home-manager.lib.homeManagerConfiguration {
    inherit pkgs;
    modules = [
      module
      {
        home = {
          username = "orchestrate-check";
          homeDirectory = "/build/orchestrate-check-home";
          stateVersion = "26.05";
        };
        xdg.enable = true;
        criomosHome.orchestrate = settings inputs.orchestrate.packages.${system};
      }
    ];
  };
in
{ inherit module settings; config = configuration.config; }
