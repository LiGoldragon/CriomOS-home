# Ethos Zero's input limits (from Ethos Zero 35.0.0): the ethos-zero CLI reads
# its three limits at each run from ~/.config/nexus/ethos-zero.datom,
# `{ <request nodes> <reader nodes> <maximum depth> }`, and refuses without it.
# Home seeds the file. The values are data, with no default here: they are
# set in ethos-zero-budget-production.json (read by
# ethos-zero-budget-production.nix), as Orchestrate's are.
# Stays for now beside logos-zero-budget.nix: former generators still read this file.
{
  config,
  lib,
  user,
  ...
}:
let
  cfg = config.criomosHome.ethosZero;
  sizeAtLeast = (import ../../../../lib/horizon-user.nix { inherit lib; }).sizeAtLeast user.size;
  count = lib.types.ints.unsigned;
in
{
  options.criomosHome.ethosZero = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = config.criomosHome.flowAgentStack.enable;
      description = "Seed Ethos Zero's budget file for this user.";
    };
    requestNodes = lib.mkOption {
      type = count;
      description = "InputLimits.RequestNodes: the most nodes a request holds.";
    };
    readerNodes = lib.mkOption {
      type = count;
      description = "InputLimits.ReaderNodes: the most nodes the reader reads.";
    };
    maximumDepth = lib.mkOption {
      type = count;
      description = "InputLimits.MaximumDepth: the deepest nesting accepted.";
    };
  };

  config = lib.mkIf (sizeAtLeast "Min" && cfg.enable) {
    xdg.configFile."nexus/ethos-zero.datom".text = ''
      { ${toString cfg.requestNodes} ${toString cfg.readerNodes} ${toString cfg.maximumDepth} }
    '';
  };
}
