# The retired endpoint still supplies the approved shared auth target and
# the compatibility client. It has no Home activation or service of its own.
{ pkgs, homeDirectory }:
let
  data = builtins.fromJSON (builtins.readFile ./codex-legacy-endpoint.json);
  package = pkgs.callPackage ../../../../owned-agents/codex {
    codexRelease = ../../../../owned-agents/codex/releases + "/${data.version}.json";
  };
  identity = data.identity.${pkgs.stdenv.hostPlatform.system} or (
    builtins.unsafeDiscardStringContext (builtins.substring 0 12 (builtins.baseNameOf package.drvPath))
  );
  home = "${homeDirectory}/.codex-next-${identity}";
in
{
  inherit package;
  homeDirectory = home;
  socket = "${home}/app-server-control/app-server-control.sock";
  authFile = "${home}/auth.json";
}
