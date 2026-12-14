{ config, lib, pkgs, inputs, ... }:
let
  settings = builtins.fromJSON (builtins.readFile ../../../../packages/agent-browser-managed/browser.json);
  package = pkgs.callPackage ../../../../packages/agent-browser-managed { inherit inputs; };
  skill = "${package}/share/agent-browser/core/SKILL.md";
in
{
  options.criomosHome.browserControl = {
    package = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = package;
      description = "Disposable Nix agent-browser command for this Home.";
    };
    codexEnvironment = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      readOnly = true;
      default = settings.codexEnvironment;
      description = "Ambient environment keys the Codex stdio browser may inherit.";
    };
    stdio = lib.mkOption {
      type = lib.types.submodule {
        options = {
          command = lib.mkOption { type = lib.types.str; };
          args = lib.mkOption { type = lib.types.listOf lib.types.str; };
        };
      };
      readOnly = true;
      default = {
        command = lib.getExe package;
        args = settings.mcpArguments;
      };
      description = "The common local MCP command used by bare interactive clients.";
    };
  };

  config = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
    home.packages = [ config.criomosHome.browserControl.package ];
    home.file = lib.genAttrs settings.homeSkillTargets (_: { source = skill; });
    xdg.configFile.${settings.xdgSkillTarget}.source = skill;
  };
}
