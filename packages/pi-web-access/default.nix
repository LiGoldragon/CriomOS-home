{ pkgs, ... }:
import ../../lib/package-pi-extension.nix {
  inherit pkgs;
  pname = "pi-web-access";
  src = ./.;
  meta = {
    description = "Pi extension for web search, content fetching, and document extraction";
    homepage = "https://github.com/nicobailon/pi-web-access";
    license = pkgs.lib.licenses.mit;
  };
}
