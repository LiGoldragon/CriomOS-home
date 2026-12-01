{ inputs, pkgs, ... }:
let
  inherit (pkgs) lib;
  system = pkgs.stdenv.hostPlatform.system;
  paired = inputs.herdr-0609.packages.${system}.herdr.overrideAttrs (previous: {
    patches = (previous.patches or [ ]) ++ [
      ../../patches/herdr/next-9eb5/codex-executable-selection.patch
    ];
  });
  server = paired.overrideAttrs (previous: {
    patches = previous.patches ++ [
      ../../patches/herdr/next-9eb5/pane-session-xdg.patch
    ];
  });
  config =
    (inputs.home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      extraSpecialArgs.user.size = "Min";
      modules = [
        ../../modules/home/profiles/min/isolated-roots.nix
        ../../modules/home/profiles/min/herdr-sessions.nix
        {
          home = {
            username = "fixture";
            homeDirectory = "/fixture";
            stateVersion = "26.11";
          };
          criomosHome.isolatedRoots.fixture = {
            home = null;
            configHome = "/fixture/flow-config";
            stateHome = "/fixture/state";
            runtimeHome = "place";
            path = [
              "/fixture/bin"
              "${paired}/bin"
            ];
          };
          criomosHome.herdrSessions = {
            fixture = {
              package = paired;
              serverPackage = server;
              paneSessionXdg = true;
              roots = "fixture";
              configRoot = "/fixture/control";
            };
            incumbent = {
              package = paired;
              roots = "fixture";
              configRoot = "/fixture/incumbent";
            };
          };
        }
      ];
    }).config;
  execStart = builtins.head (lib.toList config.systemd.user.services.herdr-fixture.Service.ExecStart);
  incumbent = lib.toList config.systemd.user.services.herdr-incumbent.Service.ExecStart;
in
assert
  incumbent == [
    "${pkgs.coreutils}/bin/env -i HOME=\${HOME} PATH=/fixture/bin:${paired}/bin XDG_CONFIG_HOME=/fixture/incumbent XDG_RUNTIME_DIR=%t/place XDG_STATE_HOME=/fixture/state ${paired}/bin/herdr --session incumbent server"
  ];
pkgs.runCommand "herdr-pane-session-xdg" { nativeBuildInputs = [ pkgs.python3 ]; } ''
  python ${./pane-env.py} ${lib.escapeShellArg execStart} ${paired}/bin/herdr ${pkgs.bash}/bin/bash
  touch "$out"
''
