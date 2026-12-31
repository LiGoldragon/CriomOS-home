{ config, inputs, lib, pkgs, ... }:
let
  usageRead = pkgs.callPackage ../../../../packages/usage-read { inherit inputs; };
in
lib.mkIf config.criomosHome.flowAgentStack.enable {
  home.file.".local/bin/usage-read".source = lib.getExe usageRead;
}
