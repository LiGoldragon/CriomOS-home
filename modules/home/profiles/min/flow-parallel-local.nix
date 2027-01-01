# The running place remains where its open sessions and links were made.
{ config, lib, ... }:
let
  declaration = builtins.fromJSON (builtins.readFile ./flow-parallel.json);
  place = declaration.agentStackPlace;
in
{
  config = lib.mkIf config.criomosHome.flowAgentStack.enable {
    criomosHome.parallelFlow = {
      enable = true;
      inherit (place) name;
      contextSources = lib.mapAttrs (
        _: directory: "${config.home.homeDirectory}/${directory}"
      ) place.contextDirectories;
    };
  };
}
