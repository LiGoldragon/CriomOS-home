# The values of Logos Zero's budget file: data, read from the JSON beside this
# file; the module that writes the file (logos-zero-budget.nix) has no default.
{ ... }:
let
  data = builtins.fromJSON (builtins.readFile ./logos-zero-budget-production.json);
in
{
  criomosHome.logosZero = {
    inherit (data) requestNodes readerNodes maximumDepth;
  };
}
