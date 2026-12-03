{ pkgs, inputs, ... }:
let
  mkConfiguration = extra: inputs.home-manager.lib.homeManagerConfiguration {
    inherit pkgs;
    extraSpecialArgs = {
      inherit inputs;
      user = {
        name = "li";
        size = "Min";
      };
    };
    modules = [
      ../../modules/home/profiles/min/default-opener.nix
      ../../modules/home/profiles/min/flow.nix
      {
        home = {
          username = "li";
          homeDirectory = "/home/li";
          stateVersion = "26.05";
        };
        criomosHome.flow.enable = true;
      }
    ] ++ [ extra ];
  };
  normalConfiguration = mkConfiguration { };
  productionRuntime = normalConfiguration.config.criomosHome.flow.package;
  selectedRuntime = productionRuntime.overrideAttrs (previous: {
    pname = "${previous.pname}-selector-test";
  });
  configuration = mkConfiguration {
    criomosHome.flow.package = selectedRuntime;
  };
  home = configuration.config;
  flow = home.criomosHome.flow;
  deployment = flow.deploymentPackage;
  service = home.systemd.user.services.flow-nexus.Service;
  activation = home.home.activation.flowOpensItsStore.data;
  validation = inputs.self.lib.flowServiceValidation { inherit pkgs configuration; };
in
assert flow.package == selectedRuntime;
assert deployment.runtime == selectedRuntime;
assert service.ExecStartPre == "${deployment.initialize}/bin/initialize-declared-flow";
assert
  service.ExecStart
  == [ "${selectedRuntime}/bin/flow-nexus \"{ %t/flow/flow.sock %t/flow/flow-meta.sock %h/.local/state/${flow.stateDirectory}/flow.sema None }\"" ];
assert service.ExecStartPost == "${deployment.ready}/bin/wait-declared-flow-ready";
assert pkgs.lib.hasInfix (builtins.unsafeDiscardStringContext "${selectedRuntime}/bin/flow-store-check") activation;
pkgs.runCommand "flow-package-selection" { } ''
  test -e ${validation}
  test "${deployment.runtime}" = "${selectedRuntime}"
  touch "$out"
''
