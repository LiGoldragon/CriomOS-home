# Logos Zero's input limits (from Logos Zero 55.0.0): the logos-zero CLI reads
# its three limits at each run from ~/.config/nexus/logos-zero.datom,
# `{ <request nodes> <reader nodes> <maximum depth> }`, and refuses without it.
# Home seeds the file. The values are data, with no default here: they are
# set in logos-zero-budget-production.json (read by
# logos-zero-budget-production.nix), as Orchestrate's are.
{
  config,
  lib,
  user,
  ...
}:
let
  cfg = config.criomosHome.logosZero;
  sizeAtLeast = (import ../../../../lib/horizon-user.nix { inherit lib; }).sizeAtLeast user.size;
  count = lib.types.ints.unsigned;
in
{
  options.criomosHome.logosZero = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = config.criomosHome.flowAgentStack.enable;
      description = "Seed Logos Zero's budget file for this user.";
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
    xdg.configFile."nexus/logos-zero.datom".text = ''
      { ${toString cfg.requestNodes} ${toString cfg.readerNodes} ${toString cfg.maximumDepth} }
    '';
  };
}
