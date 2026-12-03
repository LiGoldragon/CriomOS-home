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
    emailAddress = "flow-050-check@example.invalid";
    githubId = "flow-050-check";
    name = "flow-050-check";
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
      ../../modules/home/profiles/min/flow.nix
      ../../modules/home/profiles/min/flow-048.nix
      ../../modules/home/profiles/min/flow-049.nix
      ../../modules/home/profiles/min/flow-051.nix
      ../../modules/home/profiles/min/flow-052.nix
      ../../modules/home/profiles/min/flow-cli.nix
      ../../modules/home/profiles/min/default-opener.nix
      ../../modules/home/profiles/min/flow-050.nix
      {
        home = {
          username = "flow-050-check";
          homeDirectory = "/home/flow-050-check";
          stateVersion = "26.11";
        };
        criomosHome.flow.enable = true;
        criomosHome.flow050.enable = true;
      }
    ];
  };
  config = home.config;
  service = config.systemd.user.services.flow-nexus-050.Service;
  legacyService = config.systemd.user.services.flow-nexus.Service;
  legacyUnit = config.systemd.user.services.flow-nexus.Unit;
  unit = config.systemd.user.services.flow-nexus-050.Unit;
  flow = config.criomosHome.flow050;
  clientPackage = lib.findFirst (package: (package.name or "") == "flow-050-clients") null config.home.packages;
  wrapperFlow = lib.findFirst (package: (package.name or "") == "flow") null config.home.packages;
  wrapperFlowMeta = lib.findFirst (package: (package.name or "") == "flow-meta") null config.home.packages;
  exec = service.ExecStart;
in
assert flow.unit == "flow-nexus-050";
assert config.criomosHome.flowCli.version == "0.50";
assert config.systemd.user.services.flow-nexus.Service != null;
assert builtins.elem "curriculum-nexus.service" (legacyUnit.Wants or [ ]);
assert !(builtins.elem "curriculum-nexus.service" (legacyUnit.Requires or [ ]));
assert builtins.elem "curriculum-nexus.service" (unit.Wants or [ ]);
assert !(builtins.elem "curriculum-nexus.service" (unit.Requires or [ ]));
assert config.criomosHome.flow051.unit == "flow-nexus-051";
assert config.criomosHome.flow052.unit == "flow-nexus-052";
assert flow.stateDirectory == "flow-050";
assert flow.runtimeDirectory == "flow-050";
assert flow.presentationPrompt == null;
assert exec == [ "${flow.package}/bin/flow-nexus \"{ «%t/flow-050/flow.sock» «%t/flow-050/flow-meta.sock» «%h/.local/state/flow-050/flow.sema» None }\"" ];
assert !(builtins.any (entry: lib.hasInfix "FLOW_CORE_PRESENTATION_PROMPT" (toString entry)) (lib.toList (service.Environment or [ ])));
assert clientPackage != null;
pkgs.runCommand "flow-050-service-path" { nativeBuildInputs = [ pkgs.python3 ]; } ''
  test -n '${builtins.head exec}'
  test -x '${clientPackage}/bin/flow-0.50'
  test -x '${clientPackage}/bin/flow-meta-0.50'
  test -n '${wrapperFlow}'
  test -n '${wrapperFlowMeta}'
  grep -F 'exec flow-0.50 "$@"' '${wrapperFlow}/bin/flow'
  grep -F 'exec flow-meta-0.50 "$@"' '${wrapperFlowMeta}/bin/flow-meta'
  export EXEC_START_PRE=${lib.escapeShellArg service.ExecStartPre}
  export EXPECTED_SEND_SERVERS=${lib.escapeShellArg "Configure.SendServers.[ { «${config.criomosHome.codexNextCandidate.package}/bin/codex» «${inputs.message.packages.${pkgs.stdenv.hostPlatform.system}.default}/bin/message-mcp-send» } ]"}
  python - <<'PYDECLARATION'
  import os
  import pathlib
  import re
  import shlex

  argv = shlex.split(os.environ["EXEC_START_PRE"])
  queries = [pathlib.Path(path) for path in argv[3:]]
  by_name = {path.name: path for path in queries}
  models = by_name["models.datom"].read_text()
  rows = re.findall(r"\{ (Primary|Secondary|Tertiary|Quaternary) (Psyche|Mind|Field) ([^ }]+) \}", models)
  expected = {(layer, "Psyche"): model for layer, model in zip(
      ["Primary", "Secondary", "Tertiary", "Quaternary"],
      ["claude-fable-5-1", "claude-opus-5-5", "claude-sonnet-5-5", "claude-haiku-5-5"])}
  expected.update({(layer, aspect): model for aspect in ["Mind", "Field"] for layer, model in zip(
      ["Primary", "Secondary", "Tertiary", "Quaternary"],
      ["gpt-6-astra", "gpt-6.1-sol", "gpt-6-luna", "gpt-6-luna"])})
  assert len(rows) == 12, rows
  assert {(layer, aspect): model for layer, aspect, model in rows} == expected, rows
  send_servers = next(path for path in queries if path.name.endswith("-send-servers.datom")).read_text().strip()
  assert send_servers == os.environ["EXPECTED_SEND_SERVERS"], repr(send_servers)
  PYDECLARATION
  touch "$out"
''
