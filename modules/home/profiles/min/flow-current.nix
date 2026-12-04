# Where the bare flow and flow-meta reach: the one declaration, flowCurrent,
# of the clients of the current Nexus, in the directory named here
# (flow-0609.nix names v0609's place clients; flow-0670.nix forces v0670's
# 0.72.0 clients). Both bare-name consumers are made from it:
# ~/.local/bin/flow and flow-meta link to the clients, and pathDirectory, a
# directory holding them under the bare names, is the first directory of the
# shared Codex app-server's PATH (flow-0609.nix). Changing it here changes
# both (zdt7, dp6u, ewc6). These links were declared by flow-0607.nix until
# 0.60.7 was retired (oxlu, hz1u).
{ config, lib, pkgs, ... }:
let
  cfg = config.criomosHome.flowCurrent;
  # The directory itself when it already holds the bare names; otherwise one
  # that links the bare names to the named clients.
  pathDirectory =
    if cfg.flow == "flow" && cfg.flowMeta == "flow-meta" then
      cfg.directory
    else
      "${pkgs.runCommand "flow-current-bare-clients" { } ''
        mkdir -p $out/bin
        ln -s ${cfg.directory}/${cfg.flow} $out/bin/flow
        ln -s ${cfg.directory}/${cfg.flowMeta} $out/bin/flow-meta
      ''}/bin";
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
    pathDirectory = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = pathDirectory;
      defaultText = lib.literalExpression "a directory holding the current clients as flow and flow-meta";
      description = "A directory holding the current Nexus's clients under the bare names flow and flow-meta, for a PATH; made from the options above.";
    };
  };
  config = {
    home.file.".local/bin/flow".source = config.lib.file.mkOutOfStoreSymlink
      "${cfg.directory}/${cfg.flow}";
    home.file.".local/bin/flow-meta".source = config.lib.file.mkOutOfStoreSymlink
      "${cfg.directory}/${cfg.flowMeta}";
  };
}
