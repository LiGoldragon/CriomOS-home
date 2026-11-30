# Where the bare flow and flow-meta reach: the clients of the current Nexus,
# kept outside Home in the directory named here. flow-0606.nix links
# ~/.local/bin/flow and flow-meta to them and keeps its own clients as
# flow-old and flow-meta-old.
{ config, lib, ... }:
{
  options.criomosHome.flowCurrent = {
    directory = lib.mkOption {
      type = lib.types.str;
      default = "${config.home.homeDirectory}/.config/nexus-next-probe/bin";
      description = "The directory holding the clients of the current Nexus.";
    };
    flow = lib.mkOption {
      type = lib.types.str;
      default = "flow-next";
      description = "The current Nexus's flow client, in that directory.";
    };
    flowMeta = lib.mkOption {
      type = lib.types.str;
      default = "flow-meta-next";
      description = "The current Nexus's flow-meta client, in that directory.";
    };
  };
}
