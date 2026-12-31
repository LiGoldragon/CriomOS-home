# Select the manual candidate beside the existing AgentStack.
{ config, lib, ... }:
let
  place = (builtins.fromJSON (builtins.readFile ./flow-parallel.json)).agentStackPlace;
in
{
  config.criomosHome.parallelFlow = lib.mkIf config.criomosHome.flowAgentStack.enable {
    enable = true;
    inherit (place) name;
    contextSources = lib.mapAttrs (
      _: directory: "${config.home.homeDirectory}/${directory}"
    ) place.contextDirectories;
  };
}
