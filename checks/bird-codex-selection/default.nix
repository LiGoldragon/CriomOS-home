{ pkgs, inputs, ... }:
let
  lib = pkgs.lib;
  # Distinct fixtures prove that installing the bare command does not
  # also substitute the protected client or the next server.
  selectedServingClient = pkgs.writeShellScriptBin "codex" ''
    printf '%s\n' "$CODEX_HOME" "$@"
  '';
  selectedLaunch = pkgs.writeShellScriptBin "codex" "echo bare-launch";
  selectedNextServer = pkgs.writeShellScriptBin "codex" "echo next-server";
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
          size = "Max";
          hasPublicKey = true;
        };
        horizon.node.behavesAs.edge = false;
        hexis = fakeHexis;
      };
      modules = [
        ../../modules/home/core-packages.nix
        ../../modules/home/profiles/min/codex-remote-control.nix
        ../../modules/home/profiles/min/codex-next.nix
        {
          home.username = name;
          home.homeDirectory = "/home/${name}";
          home.stateVersion = "26.05";
          criomos.corePackages.codex = selectedServingClient;
          criomos.corePackages.codexLaunch = selectedLaunch;
          criomos.corePackages.codexNextServer = selectedNextServer;
          criomos.corePackages.claude = fakeClaude;
        }
      ];
    }).config;
  bird = mkConfiguration "bird";
  li = mkConfiguration "li";
  next = configuration: configuration.systemd.user.services.codex-remote-control-next.Service;
  birdNext = builtins.head (next bird).ExecStart;
  liNext = builtins.head (next li).ExecStart;
in
assert bird.criomosHome.codexNext.rawClientPackage == selectedServingClient;
assert li.criomosHome.codexNext.rawClientPackage == selectedServingClient;
assert builtins.elem selectedLaunch bird.home.packages;
assert builtins.elem selectedLaunch li.home.packages;
assert !(builtins.elem selectedServingClient bird.home.packages);
assert !(builtins.elem selectedServingClient li.home.packages);
assert
  birdNext
  == "${selectedNextServer}/bin/codex app-server --remote-control --listen unix:///home/bird/.codex-next/app-server-control/app-server-control.sock";
assert (next bird).Environment == [ "CODEX_HOME=/home/bird/.codex-next" ];
assert builtins.isString (next bird).ExecStartPre;
assert
  liNext
  == "${selectedNextServer}/bin/codex app-server --remote-control --listen unix:///home/li/.codex-next/app-server-control/app-server-control.sock";
assert
  builtins.attrNames bird.systemd.user.services == [
    "codex-remote-control-next"
  ];
pkgs.runCommand "bird-codex-matched-selection" { } ''
  # No Bird auth bootstrap or copy is introduced by its new preparation script.
  if grep -Eq 'auth.json|config.toml|install -m600' ${(next bird).ExecStartPre}; then
    echo 'Bird upgrade must preserve auth in place, not bootstrap another copy' >&2
    exit 1
  fi
  touch "$out"
''
