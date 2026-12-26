{
  inputs,
  pkgs,
  ...
}:
let
  inherit (pkgs) lib;
  fixtureUser = {
    name = "codex-harness-fixture";
    size = "Min";
    hasEnabled.agentStack = true;
  };
  fixtureHome = "/home/${fixtureUser.name}";
  configFor =
    user: extra:
    (inputs.home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      extraSpecialArgs = { inherit user inputs; };
      modules = [
        ../../modules/home/profiles/min/nexus-places.nix
        ../../modules/home/profiles/min/flow-agent-stack-enable.nix
        ../../modules/home/profiles/min/codex-harness-nexus.nix
        {
          options.criomosHome.codexPlain = {
            enable = lib.mkOption {
              type = lib.types.bool;
              default = true;
            };
            homeDirectory = lib.mkOption {
              type = lib.types.str;
              default = "${fixtureHome}/codex";
            };
          };
        }
        {
          home = {
            username = user.name;
            homeDirectory = fixtureHome;
            stateVersion = "26.05";
          };
          criomosHome.codexHarness.identityProducer = "/bin/false";
        }
        extra
      ];
    }).config;
  enabled = configFor fixtureUser { };
  disabled = configFor (fixtureUser // { hasEnabled.agentStack = false; }) { };
  custom = configFor fixtureUser {
    criomosHome.nexusPlaces.places = [ "trial" ];
    criomosHome.codexHarness = {
      place = "trial";
      subscriberCapacity = 32;
      restartDelay = "4s";
      startupTimeout = "15s";
    };
    criomosHome.codexPlain.enable = false;
  };
  unit = "codex-harness-pair-080";
  legacyUnits = [
    "codex-harness-nexus-040"
    "codex-harness-translator-040"
    "codex-harness-pair-070"
    "codex-reviewed-hook-approval"
  ];
  legacyActivations = [
    "codexHarnessHookFeature"
    "codexHarnessHooks"
    "codexHarnessModeHint"
    "codexHarnessReviewedHooks"
  ];
  system = pkgs.stdenv.hostPlatform.system;
  inherit (inputs.codex-harness-nexus.packages.${system}) pair cli;
  service = enabled.systemd.user.services.${unit};
  starts = lib.toList service.Service.ExecStart;
  postStarts = lib.toList service.Service.ExecStartPost;
  configure = lib.head (lib.splitString " " (lib.head postStarts));
  launch = lib.head (lib.splitString " " (lib.head starts));
  cliPath = "${cli}/bin";
in
assert !(disabled.systemd.user.services ? ${unit});
assert lib.all (name: !(enabled.systemd.user.services ? ${name})) legacyUnits;
assert lib.all (name: !(enabled.home.activation ? ${name})) legacyActivations;
assert !(enabled.home.file ? ".local/bin/codex-harness-report");
assert !(enabled.xdg.configFile ? "nexus/codex-harness-nexus.datom");
assert enabled.xdg.configFile."nexus/codex-harness.datom".text == "{ main }\n";
assert lib.elem cli enabled.home.packages;
assert service.Unit.After == [ "systemd-tmpfiles-setup.service" ];
assert (service.Unit.Wants or [ ]) == [ ];
assert service.Install.WantedBy == [ "default.target" ];
assert service.Service.Type == "exec";
assert service.Service.UMask == "0077";
assert service.Service.Restart == "on-failure";
assert lib.length starts == 1;
assert lib.length postStarts == 1;
assert custom.systemd.user.services.${unit}.Service.RestartSec == "4s";
assert custom.systemd.user.services.${unit}.Service.TimeoutStartSec == "15s";
assert custom.xdg.configFile."nexus/codex-harness.datom".text == "{ trial }\n";
assert custom.criomosHome.codexHarness.sessionsDirectories == [ ];
assert custom.criomosHome.codexHarness.threadDatabases == [ ];
pkgs.runCommand "codex-harness-pair-deployment-contract" { } ''
  test -x ${pair}/bin/codex-harness-pair
  for executable in codex-harness codex-harness-meta codex-harness-hook; do
    test -x ${cliPath}/"$executable"
  done
  test -x ${configure}
  test -x ${launch}
  grep -F 'exec ${pair}/bin/codex-harness-pair' ${launch}
  grep -F 'datom_string "$1"' ${launch}
  grep -F '${cliPath}/codex-harness-meta' ${configure}
  grep -F 'codex-harness-meta-translator.sock' ${configure}
  grep -F 'codex-harness-translator.sock' ${configure}
  grep -F 'codex-harness-meta.sock' ${configure}
  grep -F 'codex-harness.sock' ${configure}
  if grep -Eq 'Configure\.(Hooks|HookClient|CodexHomes|CodexExecutable|RemoveHook)\.' ${configure}; then
    echo 'Home startup cannot install hooks or change their trust' >&2
    exit 1
  fi
  touch "$out"
''
