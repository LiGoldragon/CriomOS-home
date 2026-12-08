{ config, inputs, lib, pkgs, ... }:
let
  cfg = config.criomosHome.orchestrate;
  packages = inputs.orchestrate.packages.${pkgs.stdenv.hostPlatform.system};
  # The mate of Home's declared place file follows the binding, not a
  # caller's isolated Herdr/Flow configuration home. Both the aggregate
  # profile and the scoped links use these exact executables.
  runtimeRoot =
    if cfg.clientRuntimeDirectory == null then
      ''/run/user/$UID''
    else
      lib.escapeShellArg cfg.clientRuntimeDirectory;
  bindClient = name: pkgs.writeShellScriptBin name ''
    export XDG_CONFIG_HOME=${lib.escapeShellArg cfg.clientConfigHome}
    export XDG_RUNTIME_DIR=${runtimeRoot}
    exec ${cfg.translatorPackage}/bin/${name} "$@"
  '';
  profile = pkgs.symlinkJoin {
    name = "orchestrate-v1-clients";
    paths = map bindClient [
      "orchestrate"
      "orchestrate-meta"
    ];
  };
  snapshot = pkgs.writeShellScriptBin "orchestrate-locks" ''
    exec ${pkgs.python3}/bin/python3 ${./snapshot.py} ${profile}/bin/orchestrate
  '';
  requireSeed = pkgs.writeShellScript "orchestrate-require-seed" ''
    seed=${lib.escapeShellArg cfg.deploymentFile}
    if ! test -f "$seed" || ! test -s "$seed"; then
      printf '%s\n' "Orchestrate deployment seed is missing or empty: $seed" >&2
      exit 1
    fi
  '';
  translator = pkgs.writeShellScript "orchestrate-deployed-translator" ''
    set -eu
    seed="$(${pkgs.coreutils}/bin/cat -- ${lib.escapeShellArg cfg.deploymentFile})"
    exec ${cfg.translatorPackage}/bin/orchestrate-translator "$seed"
  '';
  start = pkgs.writeShellScript "orchestrate-start-pair" ''
    set -eu
    : "''${RUNTIME_DIRECTORY:?}" "''${STATE_DIRECTORY:?}"
    datom_string() {
      local value=$1
      value="''${value//\\/\\\\}"
      value="''${value//»/\\»}"
      printf '«%s»' "$value"
    }
    exec ${cfg.translatorPackage}/bin/orchestrate-pair \
      "{ ${cfg.place} $(datom_string "$RUNTIME_DIRECTORY") $(datom_string "$STATE_DIRECTORY") }" \
      ${cfg.nexusPackage}/bin/orchestrate-nexus ${translator} \
      ${toString cfg.launch.deadlineMilliseconds} \
      ${toString cfg.launch.frameCapacityBytes} \
      ${toString cfg.launch.retryMilliseconds} \
      ${toString cfg.launch.metaNodes} \
      ${toString cfg.launch.metaDepth}
  '';
  positive = lib.types.ints.positive;
in
{
  options.criomosHome.orchestrate = {
    nexusPackage = lib.mkOption { type = lib.types.package; default = packages.orchestrate-nexus; };
    translatorPackage = lib.mkOption { type = lib.types.package; default = packages.orchestrate-translator; };
    clientConfigHome = lib.mkOption {
      type = lib.types.strMatching "/.+";
      readOnly = true;
      default = config.xdg.configHome;
      description = "Configuration root of the declared Orchestrate binding; the clients read its place irrespective of their caller's XDG_CONFIG_HOME.";
    };
    clientRuntimeDirectory = lib.mkOption {
      type = lib.types.nullOr (lib.types.strMatching "/.+");
      default = null;
      description = "Runtime root of the deployed binding. Null means the current UID's user-manager runtime; a caller's nested runtime is not the Orchestrate runtime.";
    };
    clients = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = profile;
    };
    lockSnapshot = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = snapshot;
    };
    place = lib.mkOption { type = lib.types.strMatching "[a-zA-Z0-9][a-zA-Z0-9_-]*"; };
    stateDirectory = lib.mkOption {
      type = lib.types.strMatching "[a-zA-Z0-9][a-zA-Z0-9_-]*(/[a-zA-Z0-9][a-zA-Z0-9_-]*)*";
      description = "A dedicated state directory relative to the user manager state root.";
    };
    deploymentFile = lib.mkOption {
      type = lib.types.strMatching "/.+";
      description = "Absolute path to the declared first TextBudget datom; never an implicit default.";
    };
    launch = {
      deadlineMilliseconds = lib.mkOption { type = positive; };
      frameCapacityBytes = lib.mkOption { type = positive; };
      retryMilliseconds = lib.mkOption { type = positive; };
      metaNodes = lib.mkOption { type = positive; };
      metaDepth = lib.mkOption { type = positive; };
    };
    restart = {
      delay = lib.mkOption { type = lib.types.str; };
      startLimitInterval = lib.mkOption { type = lib.types.str; };
      startLimitBurst = lib.mkOption { type = positive; };
    };
  };

  config = {
    assertions = [{
      assertion = !(lib.elem cfg.place (lib.attrByPath [ "criomosHome" "nexusPlaces" "places" ] [ ] config));
      message = "Orchestrate owns its runtime leaf; its place must not be registered as shared.";
    }];
    home.packages = [ cfg.clients cfg.lockSnapshot ];
    xdg.configFile."nexus/orchestrate.datom".text = "{ ${cfg.place} }\n";

    systemd.user.services.orchestrate-nexus = {
      Unit = {
        Description = "Orchestrate Nexus and its matched translator";
        StartLimitIntervalSec = cfg.restart.startLimitInterval;
        StartLimitBurst = cfg.restart.startLimitBurst;
      };
      Service = {
        Type = "exec";
        UMask = "0077";
        StateDirectory = cfg.stateDirectory;
        StateDirectoryMode = "0700";
        RuntimeDirectory = "nexus/${cfg.place}";
        RuntimeDirectoryMode = "0700";
        RuntimeDirectoryPreserve = "no";
        ExecStartPre = "${requireSeed}";
        ExecStart = "${start}";
        Restart = "on-failure";
        RestartSec = cfg.restart.delay;
      };
      Install.WantedBy = [ "default.target" ];
    };
  };
}
