{ pkgs, ... }:
import ../../lib/package-pi-extension.nix {
  inherit pkgs;
  pname = "pi-linkup";
  src = ./.;
  meta = {
    description = "Pi extension for Linkup web search, answers, and fetch";
    homepage = "https://github.com/aliou/pi-linkup";
    license = pkgs.lib.licenses.mit;
  };
}
