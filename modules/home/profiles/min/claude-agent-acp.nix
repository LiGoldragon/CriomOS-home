{ inputs, lib, pkgs, user, ... }:
let
  adapter = lib.importJSON ../../../../owned-agents/claude-agent-acp/release.json;
  system = pkgs.stdenv.hostPlatform.system;
in
{
  home.packages = lib.optional (
    (user.isCodeDev or false) && builtins.hasAttr system adapter.assets
  ) inputs.self.packages.${system}.${adapter.name};
}
