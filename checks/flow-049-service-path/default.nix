{ inputs, pkgs, ... }:
let
  lib = pkgs.lib;
  user = {
    size = "Min";
    useColemak = false;
    hasPublicKey = false;
    gitSigningKey = "";
    matrixId = "";
    isMultimediaDev = false;
    emailAddress = "flow-049-check@example.invalid";
    githubId = "flow-049-check";
    name = "flow-049-check";
    publicKeys = [ ];
  };
  home = inputs.home-manager.lib.homeManagerConfiguration {
    inherit pkgs;
    extraSpecialArgs = {
      inherit inputs user;
      horizon = import ../../fixtures/horizon.nix;
      hexis = inputs.hexis.packages.${pkgs.stdenv.hostPlatform.system}.default;
      rustToolchain = pkgs.rustc;
    };
    modules = [
      ../../modules/home/core-packages.nix
      ../../modules/home/profiles/min/codex-next-candidate.nix
      ../../modules/home/profiles/min/herdr.nix
      ../../modules/home/profiles/min/default-opener.nix
      ../../modules/home/profiles/min/flow-049.nix
      {
        home = {
          username = "flow-049-check";
          homeDirectory = "/home/flow-049-check";
          stateVersion = "26.11";
        };
        criomosHome.flow049.enable = true;
      }
    ];
  };
  config = home.config;
  service = config.systemd.user.services.flow-nexus-049.Service;
  unit = config.systemd.user.services.flow-nexus-049.Unit;
  flow = config.criomosHome.flow049;
  clientPackage = lib.findFirst (package: (package.name or "") == "flow-049-clients") null config.home.packages;
  exec = service.ExecStart;
in
assert builtins.elem "curriculum-nexus.service" (unit.Wants or [ ]);
assert !(builtins.elem "curriculum-nexus.service" (unit.Requires or [ ]));
assert flow.unit == "flow-nexus-049";
assert flow.stateDirectory == "flow-049";
assert flow.runtimeDirectory == "flow-049";
assert flow.presentationPrompt == null;
assert exec == [ "${flow.package}/bin/flow-nexus \"{ «%t/flow-049/flow.sock» «%t/flow-049/flow-meta.sock» «%h/.local/state/flow-049/flow.sema» None }\"" ];
assert !(builtins.any (entry: lib.hasInfix "FLOW_CORE_PRESENTATION_PROMPT" (toString entry)) (lib.toList (service.Environment or [ ])));
assert clientPackage != null;
pkgs.runCommand "flow-049-service-path" { } ''
  test -n '${builtins.head exec}'
  test -x '${clientPackage}/bin/flow-0.49'
  test -x '${clientPackage}/bin/flow-meta-0.49'
  touch "$out"
''
