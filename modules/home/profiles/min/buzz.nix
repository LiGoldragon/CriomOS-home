{ pkgs, ... }:
{
  # Package the client tools for supported targets; do not start anything.
  home.packages = builtins.attrValues (import ../../../../lib/buzz { inherit pkgs; });
}
