# This Home follows the Communication cut. Default-target startup uses the
# same pair and state as the manual-start carrier.
{
  config,
  inputs,
  lib,
  pkgs,
  user,
  ...
}:
let
  cfg = config.criomosHome.communicationNexus;
  cut = builtins.fromJSON (builtins.readFile ./communication-cut.json);
  places = config.criomosHome.nexusPlaces;
  sizeAtLeast = (import ../../../../lib/horizon-user.nix { inherit lib; }).sizeAtLeast user.size;
  package = inputs.communication-nexus.packages.${pkgs.stdenv.hostPlatform.system}.default;
  state = "%S/nexus/${cut.place}";
  oldFlowPlace = (builtins.fromJSON (builtins.readFile ./flow-agent-stack.json)).place;
  mainFlow = lib.optional config.criomosHome.flowAgentStack.enable
    "flow-nexus-${lib.removePrefix "v" oldFlowPlace}.service";
  referenceFlows = mainFlow ++ lib.optional (config.criomosHome.flowNexus.enable or false)
    "flow-nexus-${config.criomosHome.flowNexus.place}.service";
  rootStorePaths = lib.escapeShellArgs [
    (import ../../../../lib/matrix-store-roots.nix { inherit lib pkgs; })
    "${state}/communication.store-roots"
    "${state}/communication.matrix"
    "${state}/programs.signal"
  ];
  clients = pkgs.runCommand "communication-nexus-clients" { } ''
    mkdir -p "$out/bin"
    for client in say communication-mcp communication-reference-mcp; do
      ln -s ${package}/bin/$client "$out/bin/$client"
    done
  '';
  rebindReference = pkgs.writeShellApplication {
    name = "communication-rebind-reference";
    runtimeInputs = [ pkgs.jq pkgs.coreutils ];
    text = builtins.readFile ../../../../lib/communication-rebind-reference.sh;
  };
  translator = "communication-translator";
  start = name: sockets: {
    Unit = {
      Description = "${name} at ${cut.place}";
      X-SwitchMethod = "keep-old";
      After = [ places.unit ];
    };
    Service = {
      Type = "exec";
      WorkingDirectory = state;
      UMask = "0077";
      ExecStartPre = "${pkgs.coreutils}/bin/rm -f -- ${lib.escapeShellArgs sockets}";
      ExecStart = "${package}/bin/${name}";
      TimeoutStopSec = cut.stopTimeout;
      Restart = "on-failure";
      RestartSec = cfg.restartDelay;
    };
  };
in
{
  options.criomosHome.communicationNexus = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = config.criomosHome.flowAgentStack.enable;
      description = "Serve the Communication Nexus for this user.";
    };
    place = lib.mkOption {
      type = lib.types.strMatching "[a-z][a-z0-9-]*";
      default = "main";
      description = "The place the Communication Nexus runs at; one of criomosHome.nexusPlaces.places.";
    };
    unit = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = "communication-nexus";
      description = "The unit running the Communication Nexus.";
    };
    restartDelay = lib.mkOption {
      type = lib.types.str;
      default = "2s";
      description = "Delay before a failed Communication service is started again.";
    };
    package = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = package;
    };
    clients = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = clients;
      description = "Matched Communication text client and MCP, on PATH.";
    };
  };

  config = lib.mkIf (sizeAtLeast "Min" && cfg.enable) {
    assertions = [
      {
        assertion = builtins.elem cfg.place places.places && cfg.place != cut.place;
        message = "The old Communication place must be declared and separate from ${cut.place}.";
      }
    ];
    criomosHome.nexusPlaces.places = [ cut.place ];
    home.packages = [ clients ];
    # Keep the incumbent selector for the old pair and its return.
    xdg.configFile."nexus/communication.datom".text = ''
      { ${cfg.place} }
    '';
    systemd.user.services = {
      ${translator} = start translator [ "translator" "translator-meta" "tuning" ];
      ${cfg.unit} = lib.recursiveUpdate (start cfg.unit [ "nexus" "nexus-meta" ]) {
        Unit.After = [ places.unit "${translator}.service" ] ++ mainFlow;
        Unit.Requires = [ "${translator}.service" ];
        Unit.Wants = mainFlow;
        Service.ExecStartPre = [
          (start cfg.unit [ "nexus" "nexus-meta" ]).Service.ExecStartPre
          rootStorePaths
        ];
        Install.WantedBy = [ "default.target" ];
      };
      communication-nexus-reference = {
        Unit = {
          Description = "Match the scoped Communication tool before Flow opens threads";
          After = [ places.unit ];
          Before = referenceFlows;
          X-SwitchMethod = "keep-old";
        };
        Install.WantedBy = referenceFlows;
        Service = {
          Type = "oneshot";
          RemainAfterExit = true;
          UMask = "0077";
          ExecStart = "${lib.getExe rebindReference} ${lib.escapeShellArgs [
            "%S/nexus/${cfg.place}/${cut.reference}"
            "${package}/bin/communication-reference-mcp"
            "${config.xdg.stateHome}/nexus/${cut.place}/translator"
            "${state}/direction-matrix.before.json"
          ]}";
        };
      };
    };
  };
}
