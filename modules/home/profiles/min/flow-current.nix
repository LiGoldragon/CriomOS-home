# Where the bare flow and flow-meta reach: the clients of the current Nexus,
# in the directory named here (flow-0609.nix names v0609's place clients).
# ~/.local/bin/flow and flow-meta link to them. flow-0670.nix forces both to
# v0670's matched clients (zdt7). These links were declared by flow-0607.nix until 0.60.7
# was retired (oxlu, hz1u).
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
  config = {
    home.file.".local/bin/flow".source = config.lib.file.mkOutOfStoreSymlink
      "${config.criomosHome.flowCurrent.directory}/${config.criomosHome.flowCurrent.flow}";
    home.file.".local/bin/flow-meta".source = config.lib.file.mkOutOfStoreSymlink
      "${config.criomosHome.flowCurrent.directory}/${config.criomosHome.flowCurrent.flowMeta}";
  };
}
