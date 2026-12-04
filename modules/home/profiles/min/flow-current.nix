# The one wrapper flow and the one flow-meta: ~/.local/bin/flow and
# ~/.local/bin/flow-meta, links to the clients of the current Nexus named
# here (flow-0609.nix names v0609's place clients; flow-0670.nix forces
# v0670's 0.72.0 clients). ~/.local/bin is the one stable place a PATH
# holds to reach the bare names, the shared Codex app-server's included
# (flow-0609.nix), so a version change moves only these two links, at
# activation, and no unit (zdt7, dp6u, ewc6, 022q). These links were
# declared by flow-0607.nix until 0.60.7 was retired (oxlu, hz1u).
{ config, lib, ... }:
let
  cfg = config.criomosHome.flowCurrent;
in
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
      "${cfg.directory}/${cfg.flow}";
    home.file.".local/bin/flow-meta".source = config.lib.file.mkOutOfStoreSymlink
      "${cfg.directory}/${cfg.flowMeta}";
  };
}
