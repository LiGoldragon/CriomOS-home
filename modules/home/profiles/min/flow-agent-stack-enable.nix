{ lib, user, ... }:
{
  options.criomosHome.flowAgentStack.enable = lib.mkOption {
    type = lib.types.bool;
    readOnly = true;
    default = user.hasEnabled.agentStack;
    description = "Whether Horizon enables AgentStack for this Home.";
  };
}
