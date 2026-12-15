{ pkgs, inputs, ... }:
let
  lib = pkgs.lib;
  system = pkgs.stdenv.hostPlatform.system;
  user = {
    name = "li";
    size = "Min";
    capabilities = [ ];
  };
  configuration =
    (inputs.home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      extraSpecialArgs = {
        inherit inputs user;
        horizon.node.behavesAs.edge = false;
        hexis = inputs.hexis.packages.${system}.default;
      };
      modules = [
        ../../modules/home/core-packages.nix
        ../../modules/home/profiles/min/codex-remote-control.nix
        ../../modules/home/profiles/min/codex-plain.nix
        ../../modules/home/profiles/min/herdr.nix
        {
          home.username = user.name;
          home.homeDirectory = "/home/li";
          home.stateVersion = "26.05";
          criomosHome.codexPlain.enable = true;
        }
      ];
    }).config;
  herdrPackage = configuration.criomosHome.herdr.package;
  expectedPathPackage = pkgs.callPackage ../../owned-agents/codex { inherit inputs; };
  expectedServingPackage = pkgs.callPackage ../../owned-agents/codex-plain { };
  pathPackage = builtins.head (
    builtins.filter (package: lib.getName package == lib.getName expectedPathPackage) configuration.home.packages
  );
  stableClient = configuration.criomosHome.herdr.stableCodexClientPackage;
  plainClient = configuration.criomosHome.codexPlain.clientPackage;
  configToml = builtins.readFile configuration.xdg.configFile."herdr/config.toml".source;
in
assert
  builtins.match ".*codex_executables.*codex-stable-flow-client.*codex-plain-flow-client.*" configToml
  != null;
assert lib.hasInfix (builtins.unsafeDiscardStringContext "\"${plainClient}/bin/codex-plain-flow-client\"") configToml;
assert builtins.elem plainClient configuration.home.packages;
assert pathPackage == expectedPathPackage;
assert configuration.criomos.corePackages.codex == expectedServingPackage;
assert configuration.criomosHome.codexPlain.package == expectedServingPackage;
assert !(lib.hasInfix "codex-next-flow-client" configToml);
pkgs.runCommand "herdr-agent-executable-contract" { } ''
  set -eu
  stable=${stableClient}/bin/codex-stable-flow-client

  grep -F 'export CODEX_HOME=' "$stable"
  grep -F 'exec ${expectedServingPackage}/bin/codex "$@"' "$stable"
  ! grep -F -- '--remote' "$stable"

  ${herdrPackage}/bin/herdr --help | grep -F 'agent <subcommand>'
  mkdir -p "$out"
  cp ${configuration.xdg.configFile."herdr/config.toml".source} "$out/config.toml"
''
