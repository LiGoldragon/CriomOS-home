{ inputs, pkgs, ... }:
# Home declares the plain client and its default config, never a server.
let
  inherit (pkgs) lib;
  mkHome =
    extraModule:
    inputs.home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      extraSpecialArgs = {
        inherit inputs;
        user = {
          capabilities = [ ];
          size = "Min";
          useColemak = false;
          hasPublicKey = false;
          gitSigningKey = "";
          matrixId = "";
          isMultimediaDev = false;
          emailAddress = "herdr-server-check@example.invalid";
          githubId = "herdr-server-check";
          name = "herdr-server-check";
          publicKeys = [ ];
        };
        horizon.node = {
          name = "herdr-server-check";
          machine.architecture = "x86_64";
        };
        hexis = inputs.hexis.packages.${pkgs.stdenv.hostPlatform.system}.default;
        rustToolchain = pkgs.rustc;
      };
      modules = [
        ../../modules/home/core-packages.nix
        ../../modules/home/profiles/min/codex-next.nix
        ../../modules/home/profiles/min/default.nix
        {
          home = {
            username = "herdr-server-check";
            homeDirectory = "/home/herdr-server-check";
            stateVersion = "26.11";
          };
        }
        extraModule
      ];
    };
  home = (mkHome { }).config;
  herdrPackage = home.criomosHome.herdr.package;
  checks = [
    {
      ok = !(home.systemd.user.services ? herdr-server) && !(home.systemd.user.services ? herdr-v0670);
      msg = "Home declares a retired Herdr server";
    }
    {
      ok = home.xdg.configFile ? "herdr/config.toml" && !(home.home.activation ? herdrServerHandoverGuard);
      msg = "Default Herdr configuration missing or stale server activation guard remains";
    }
  ];
  failures = lib.filter (check: !check.ok) checks;
in
if failures != [ ] then
  throw (lib.concatMapStringsSep "\n" (check: check.msg) failures)
else
  pkgs.runCommand "herdr-server" { } ''
    set -eu
    test -x ${herdrPackage}/bin/herdr
    ${herdrPackage}/bin/herdr --version | grep -qx 'herdr 0.9.5'
    touch $out
  ''
