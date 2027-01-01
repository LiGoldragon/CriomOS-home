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
    # Before the ordinary link changes, keep interactive flow
    # on the same place that his already running shells use.
    programs.zsh.initContent = lib.mkAfter ''
      if [[ -o interactive && -z ''${FLOW_ID-} && -z ''${FLOW_SOCKET-} && -z ''${FLOW_CODEX_BINDING-} ]]; then
        alias -- ${lib.escapeShellArg "flow=${config.home.homeDirectory}/.local/bin/flow-${place.name}"}
      fi
    '';
  };
}
