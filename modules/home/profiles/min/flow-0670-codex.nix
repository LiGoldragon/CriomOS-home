# Codex tools inherit the app-server's PATH, not the Herdr pane's.
# v0670's client uses the shared Codex home.
{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  flow = config.criomosHome.flow0670;
  cfg = flow.codex;
  system = pkgs.stdenv.hostPlatform.system;
  home = config.home.homeDirectory;
  native = "${legacyEndpoint.package}/bin/codex";
  path = lib.concatStringsSep ":" config.criomosHome.isolatedRoots.v0670.path;
  # Keep the legacy client on the same native executable and home after
  # retiring the listener. The shared convenience client has its own pointer.
  legacyEndpoint = import ./codex-legacy-endpoint.nix { inherit pkgs; homeDirectory = home; };
  sharedClient = pkgs.writeShellApplication {
    name = "codex-v0670-shared";
    text = ''
      export CODEX_HOME=${lib.escapeShellArg legacyEndpoint.homeDirectory}
      export PATH=${lib.escapeShellArg path}
      export __NIXOS_SET_ENVIRONMENT_DONE=1
      exec ${native} "$@"
    '';
  };
  sharedExecutable = "${sharedClient}/bin/codex-v0670-shared";
  datomDirectory = builtins.dirOf flow.nexusConfiguration.file;
  flowMcp = inputs.flow-mcp-0670.packages.${system}.flow-mcp;
in
{
  options.criomosHome.flow0670.codex = {
    enable = lib.mkEnableOption "the shared Codex client for Flow v0670";
    models = lib.mkOption {
      type = lib.types.listOf (lib.types.strMatching "[A-Za-z0-9._-]+");
      # As v0670 serves them live, in its order.
      default = [
        "gpt-6-luna"
        "gpt-6.2-sol"
        "gpt-6.2-astra"
      ];
      description = "Exact native models served through v0670's shared Codex endpoint.";
    };
  };

  config = lib.mkIf (flow.enable && cfg.enable) {
    # Preserve the legacy endpoint record while the compatibility client remains declared.
    criomosHome.flow0670.nexusConfiguration.codexEndpoints.next = {
      home = legacyEndpoint.homeDirectory;
      clientPath = sharedExecutable;
      controlSocketPath = legacyEndpoint.socket;
      models = cfg.models;
    };

    home.file = lib.mkIf flow.runDaemon {
      # Apply by hand with v0670's meta client after comparing the full
      # SendServers family. The native executable, not its wrapper, is
      # the kernel identity checked for Codex shell-tool ancestry.
      "${lib.removePrefix "${home}/" datomDirectory}/configure-codex-send-servers.datom".text = ''
        Configure.SendServers.[ { «${native}» «${flowMcp}/bin/flow-mcp» } ]
      '';
    };
  };
}
