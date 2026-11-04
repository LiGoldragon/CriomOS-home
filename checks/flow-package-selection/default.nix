{ pkgs, inputs, ... }:
let
  selectedRuntime = inputs.flow.packages.${pkgs.stdenv.hostPlatform.system}.default;
  configuration = inputs.self.homeConfigurations.li.extendModules {
    modules = [ { criomosHome.flow.package = selectedRuntime; } ];
  };
  home = configuration.config;
  flow = home.criomosHome.flow;
  deployment = flow.deploymentPackage;
  service = home.systemd.user.services.flow-nexus.Service;
  activation = home.home.activation.flowOpensItsStore.data;
in
assert flow.package == selectedRuntime;
assert deployment.runtime == selectedRuntime;
assert service.ExecStartPre == "${deployment.initialize}/bin/initialize-declared-flow";
assert
  service.ExecStart
  == "${selectedRuntime}/bin/flow-nexus \"{ %t/flow/flow.sock %t/flow/flow-meta.sock %h/.local/state/${flow.stateDirectory}/flow.sema None }\"";
assert service.ExecStartPost == "${deployment.ready}/bin/wait-declared-flow-ready";
assert pkgs.lib.hasInfix "${selectedRuntime}/bin/flow-store-check" activation;
pkgs.runCommand "flow-package-selection" { } ''
  test "${deployment.runtime}" = "${selectedRuntime}"
  touch "$out"
''
