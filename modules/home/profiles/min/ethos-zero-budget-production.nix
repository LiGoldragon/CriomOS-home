# The values of Ethos Zero's budget file: data, read from the JSON beside this
# file; the module that writes the file (ethos-zero-budget.nix) has no default.
{ ... }:
let
  data = builtins.fromJSON (builtins.readFile ./ethos-zero-budget-production.json);
in
{
  criomosHome.ethosZero = {
    inherit (data) requestNodes readerNodes maximumDepth;
  };
}
