{
  pkgs,
  configuration,
}:
let
  config = configuration.config;
  flow = config.criomosHome.flow;
  deployment = flow.deploymentPackage;
  service = config.systemd.user.services.flow-nexus.Service;
  expectedStart = "${deployment.runtime}/bin/flow-nexus \"${flow.nexusArguments}\"";
in
assert deployment.runtime == flow.package;
assert service.ExecStartPre == "${deployment.initialize}/bin/initialize-declared-flow";
assert service.ExecStart == [ expectedStart ];
assert service.ExecStartPost == "${deployment.ready}/bin/wait-declared-flow-ready";
pkgs.runCommand "flow-service-validation"
  {
    nativeBuildInputs = [ pkgs.coreutils ];
  }
  ''
    for name in flow-nexus flow-hook; do
      test "$(readlink -f ${deployment}/bin/$name)" = "${deployment.runtime}/bin/$name"
    done
    test -x ${deployment}/bin/flow-0.44
    test -x ${deployment}/bin/flow-meta-0.44
    ${deployment}/bin/flow-0.44 --version > cli-version
    ${deployment}/bin/flow-nexus --version > nexus-version
    test "$(cut -d ' ' -f 2 cli-version)" = "$(cut -d ' ' -f 2 nexus-version)"
    touch "$out"
  ''
