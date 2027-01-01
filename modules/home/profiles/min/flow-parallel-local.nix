# Select the candidate beside the existing AgentStack.
{ config, lib, ... }:
let
  declaration = builtins.fromJSON (builtins.readFile ./flow-parallel.json);
  place = declaration.agentStackPlace;
  stock = (builtins.fromJSON (builtins.readFile ./flow-agent-stack.json)).clients.ordinary;
  interactive = declaration.interactiveClient;
  selection = lib.escapeShellArg "${config.xdg.stateHome}/${place.name}/${interactive.selectionFile}";
  clientAlias =
    name: executable:
    lib.escapeShellArg "${name}=${lib.escapeShellArg "${config.home.homeDirectory}/.local/bin/${executable}"}";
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
    programs.zsh.initContent = lib.mkAfter ''
      if [[ -o interactive && -z ''${FLOW_ID-} && -z ''${FLOW_SOCKET-} && -z ''${FLOW_CODEX_BINDING-} &&
            -r ${selection} && "$(<${selection})" == ${lib.escapeShellArg interactive.candidateSelection} ]]; then
        alias -- ${clientAlias interactive.candidateAlias "flow-${place.name}"}
        alias -- ${clientAlias interactive.stockAlias stock}
      fi
    '';
  };
}
