{ pkgs, inputs, ... }:
let
  lib = pkgs.lib;
  # Distinct fixtures prove that installing the bare command does not
  # also substitute the protected client or the next server.
  selectedServingClient = pkgs.writeShellScriptBin "codex" ''
    printf '%s\n' "$CODEX_HOME" "$@"
  '';
  selectedLaunch = pkgs.writeShellScriptBin "codex" "echo bare-launch";
  fakeClaude = pkgs.writeShellScriptBin "claude" "exit 0";
  fakeHexis = pkgs.writeShellScriptBin "hexis" "exit 0";
  testInputs = inputs // {
    hexis.lib.mkManagedConfig = { lib, ... }: lib.hm.dag.entryAfter [ "writeBoundary" ] "";
  };
  mkConfiguration =
    name:
    (inputs.home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      extraSpecialArgs = {
        inputs = testInputs;
        user = {
          inherit name;
          capabilities = lib.optional (name == "bird") "StableCodex";
          hasEnabled.agentStack = false;
          size = "Max";
          hasPublicKey = true;
        };
        horizon.node.behavesAs.edge = false;
        hexis = fakeHexis;
      };
      modules = [
        ../../modules/home/core-packages.nix
        ../../modules/home/profiles/min/codex-remote-control.nix
        ../../modules/home/profiles/min/codex-current.nix
        {
          home.username = name;
          home.homeDirectory = "/home/${name}";
          home.stateVersion = "26.05";
          criomos.corePackages.codex = selectedServingClient;
          criomos.corePackages.codexLaunch = selectedLaunch;
          criomos.corePackages.claude = fakeClaude;
        }
      ];
    }).config;
  bird = mkConfiguration "bird";
  li = mkConfiguration "li";
in
assert builtins.elem selectedLaunch bird.home.packages;
assert builtins.elem selectedLaunch li.home.packages;
assert !(builtins.elem selectedServingClient bird.home.packages);
assert !(builtins.elem selectedServingClient li.home.packages);
assert bird.systemd.user.services == { };
assert li.systemd.user.services == { };
assert !(bird.home.file ? ".local/bin/codex-next");
assert !(li.home.file ? ".local/bin/codex-next");
assert !(bird.home.activation ? mergeCodexNextStatusLine);
assert !(li.home.activation ? mergeCodexNextStatusLine);
pkgs.runCommand "bird-codex-matched-selection" { } ''
  touch "$out"
''
