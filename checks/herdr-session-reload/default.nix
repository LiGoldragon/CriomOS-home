{ inputs, pkgs, ... }:
# The activation's reload functions, run against stub Herdr replies: no real
# Herdr, no systemd, no store path built beyond the stubs' tools. The functions
# are the text herdr-sessions.nix sources in the activation script
# (criomosHome.herdrSessionsReloadFunctions), not a copy.
let
  configuration =
    (inputs.home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      extraSpecialArgs = {
        inherit inputs;
        user = {
          name = "herdr-session-reload-check";
          size = "Min";
          capabilities = [ ];
        };
      };
      modules = [
        ../../modules/home/profiles/min/isolated-roots.nix
        ../../modules/home/profiles/min/herdr-sessions.nix
        {
          home = {
            username = "herdr-session-reload-check";
            homeDirectory = "/home/herdr-session-reload-check";
            stateVersion = "26.11";
          };
          criomosHome.herdrSessions.check = {
            package = pkgs.coreutils;
            configRoot = "/home/herdr-session-reload-check/.config/herdr-check";
            configText = "[agents]\n";
          };
        }
      ];
    }).config;
  functions = pkgs.writeText "herdr-session-reload-functions.bash" configuration.criomosHome.herdrSessionsReloadFunctions;
in
pkgs.runCommand "herdr-session-reload"
  {
    nativeBuildInputs = [
      pkgs.bash
      pkgs.coreutils
      pkgs.gnugrep
      pkgs.diffutils
      pkgs.jq
    ];
  }
  ''
    set -eu
    ${pkgs.bash}/bin/bash ${./run-fixtures.bash} ${functions} ${inputs.home-manager}/lib/bash/home-manager.sh ${./fixtures} ${pkgs.bash}/bin/bash
    mkdir -p "$out"
    cp ${functions} "$out/functions.bash"
  ''
