# Ethos Zero's budget file, ~/.config/nexus/ethos-zero.datom: `{ 4096 4096 4096 }`
# from the JSON data, for an AgentStack user only; the limits are options with
# no default, so other values are only data.
{ inputs, pkgs, ... }:
let
  inherit (pkgs) lib;
  mkHome =
    agentStack: extra:
    (inputs.home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      extraSpecialArgs = {
        inherit inputs;
        user = {
          hasEnabled = { inherit agentStack; };
          name = "fixture";
          size = "Min";
        };
      };
      modules = [
        ../../modules/home/profiles/min/flow-agent-stack-enable.nix
        ../../modules/home/profiles/min/ethos-zero-budget.nix
        {
          home = {
            username = "fixture";
            homeDirectory = "/home/fixture";
            stateVersion = "26.11";
          };
        }
      ]
      ++ extra;
    }).config;
  production = [ ../../modules/home/profiles/min/ethos-zero-budget-production.nix ];
  stack = mkHome true production;
  basic = mkHome false production;
  other = mkHome true [
    {
      criomosHome.ethosZero = {
        requestNodes = 10;
        readerNodes = 20;
        maximumDepth = 3;
      };
    }
  ];
  file = "nexus/ethos-zero.datom";
in
assert stack.xdg.configFile.${file}.text == "{ 4096 4096 4096 }\n";
assert other.xdg.configFile.${file}.text == "{ 10 20 3 }\n";
assert !(basic.xdg.configFile ? ${file});
pkgs.runCommand "ethos-zero-budget" { } ''
  touch "$out"
''
