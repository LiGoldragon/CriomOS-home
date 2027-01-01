{ inputs, pkgs }:
{ agentStack, extraModules ? [ ] }:
let
  inherit (pkgs) lib;
  profile = ../../modules/home/profiles/min;
in
(inputs.home-manager.lib.homeManagerConfiguration {
  inherit pkgs;
  extraSpecialArgs = {
    inherit inputs;
    user = {
      capabilities = [ ];
      hasEnabled = { inherit agentStack; };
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
    (profile + "/flow-parallel.nix")
    (profile + "/flow-parallel-local.nix")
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
        xdg.configFile."herdr/config.toml".text = "";
        criomosHome.herdr.package = pkgs.writeShellScriptBin "herdr" "exit 0";
        criomosHome.parallelFlow.herdrPackage = pkgs.writeShellScriptBin "herdr" "exit 0";
      };
    }
  ]
  ++ extraModules;
}).config
