{ pkgs, inputs, ... }:
let
  user = {
    name = "li";
    size = "Min";
  };
  configuration =
    (inputs.home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      extraSpecialArgs = { inherit inputs user; };
      modules = [
        ../../modules/home/core-packages.nix
        ../../modules/home/profiles/min/codex-next.nix
        ../../modules/home/profiles/min/codex-next-candidate.nix
        ../../modules/home/profiles/min/herdr.nix
        ../../modules/home/profiles/min/flow.nix
        {
          home.username = user.name;
          home.homeDirectory = "/home/li";
          home.stateVersion = "26.05";
        }
      ];
    }).config;
  configuredSound =
    (inputs.home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      extraSpecialArgs = { inherit inputs user; };
      modules = [
        ../../modules/home/core-packages.nix
        ../../modules/home/profiles/min/codex-next.nix
        ../../modules/home/profiles/min/codex-next-candidate.nix
        ../../modules/home/profiles/min/herdr.nix
        ../../modules/home/profiles/min/flow.nix
        {
          home.username = user.name;
          home.homeDirectory = "/home/li";
          home.stateVersion = "26.05";
          criomosHome.herdr.sound = {
            enabled = false;
            quietHours = {
              start = "22:30";
              end = "05:15";
            };
          };
        }
      ];
    }).config;
  herdrPackage = configuration.criomosHome.herdr.package;
  stableClient = configuration.criomosHome.herdr.stableCodexClientPackage;
  nextRaw = configuration.criomosHome.codexNextCandidate.package;
  nextClient = configuration.criomosHome.codexNextCandidate.clientPackage;
  nextRemoteClient = configuration.criomosHome.codexNextCandidate.remoteClientPackage;
  flowEnvironment = configuration.systemd.user.services.flow-nexus.Service.Environment;
  configToml = builtins.readFile configuration.xdg.configFile."herdr/config.toml".source;
  configuredSoundToml = builtins.readFile configuredSound.xdg.configFile."herdr/config.toml".source;
in
assert
  builtins.match ".*codex_executables.*codex-stable-flow-client.*codex-next-flow-client.*" configToml
  != null;
assert
  pkgs.lib.hasInfix ''
    [ui.sound]
    enabled = true

    [ui.sound.quiet_hours]
    start = "21:00"
    end = "06:00"
  '' configToml;
assert
  pkgs.lib.hasInfix ''
    [ui.sound]
    enabled = false

    [ui.sound.quiet_hours]
    start = "22:30"
    end = "05:15"
  '' configuredSoundToml;
assert pkgs.lib.hasPrefix "${
  inputs.flow.packages.${pkgs.stdenv.hostPlatform.system}.default
}/bin/flow-nexus " (builtins.head configuration.systemd.user.services.flow-nexus.Service.ExecStart);
assert builtins.all (
  entry:
  !(pkgs.lib.hasPrefix "FLOW_" entry)
  || entry == "FLOW_CORE_PRESENTATION_PROMPT=/home/li/primary/flows/9ef2c5/prompts/presentation-maker.md"
) flowEnvironment;
pkgs.runCommand "herdr-agent-executable-contract" { } ''
  set -eu
  stable=${stableClient}/bin/codex-stable-flow-client
  next=${nextClient}/bin/codex-next-flow-client
  remote=${nextRemoteClient}/bin/codex-next

  grep -F 'export CODEX_HOME=' "$stable"
  grep -F 'exec ${configuration.criomos.corePackages.codex}/bin/codex "$@"' "$stable"
  ! grep -F -- '--remote' "$stable"
  grep -F 'export CODEX_HOME=' "$next"
  grep -F 'exec ${nextRaw}/bin/codex "$@"' "$next"
  ! grep -F -- '--remote' "$next"
  grep -F -- '--remote' "$remote"

  ${herdrPackage}/bin/herdr --help | grep -F 'agent <subcommand>'
  ${herdrPackage}/bin/herdr --help | grep -F 'sound'
  mkdir -p "$out"
  cp ${configuration.xdg.configFile."herdr/config.toml".source} "$out/config.toml"
''
