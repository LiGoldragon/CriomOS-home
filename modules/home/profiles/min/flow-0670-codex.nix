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
  native = "${candidate.package}/bin/codex";
  path = lib.concatStringsSep ":" config.criomosHome.isolatedRoots.v0670.path;
  # v0670's Codex seats, TUI and proxy, run on the one authenticated home
  # of the Flow seat's app-server (codex-current.nix); no
  # login of their own. Its PATH is v0670's, so anything the TUI spawns
  # reaches v0670. It runs the Codex that app-server runs.
  candidate = config.criomosHome.codexAppServers.flowSeatServer;
  sharedClient = pkgs.writeShellApplication {
    name = "codex-v0670-shared";
    text = ''
      export CODEX_HOME=${lib.escapeShellArg candidate.homeDirectory}
      export PATH=${lib.escapeShellArg path}
      export __NIXOS_SET_ENVIRONMENT_DONE=1
      exec ${native} "$@"
    '';
  };
  sharedExecutable = "${sharedClient}/bin/codex-v0670-shared";
  # The allowlist names exactly the Flow endpoint's clientPath, in the
  # session whose configuration root is the Nexus's HerdrConfigRoot: Herdr
  # compares the requested executable exactly, so any other wrapper would
  # refuse every v0670 Codex launch (agent_executable_not_allowed). Read from
  # the merged values, not from sharedExecutable, so an override cannot slip by.
  herdrSession = config.criomosHome.herdrSessions.${flow.nexusConfiguration.herdrSessionName};
  allowlistInvariant = {
    holds =
      herdrSession.configText == ''
        [agents]
        codex_executables = [${builtins.toJSON flow.nexusConfiguration.codexEndpoints.next.clientPath}]
      ''
      && herdrSession.configRoot == flow.nexusConfiguration.herdrConfigRoot;
    message = "criomosHome.flow0670: v0670's Herdr codex_executables is exactly codexEndpoints.next.clientPath, in the session at herdrConfigRoot.";
  };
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
    # The endpoint is the shared app-server's: its home and control socket
    # come from the one candidate option, as the wrapper's CODEX_HOME does.
    criomosHome.flow0670.nexusConfiguration.codexEndpoints.next = {
      home = candidate.homeDirectory;
      clientPath = sharedExecutable;
      controlSocketPath = candidate.socket;
      models = cfg.models;
    };

    # v0670's Herdr configuration, written and, when it changes, reloaded
    # into the running server by herdr-sessions.nix. The same store path as
    # the endpoint's clientPath: Herdr compares the requested executable
    # exactly.
    criomosHome.herdrSessions.${flow.nexusConfiguration.herdrSessionName}.configText = ''
      [agents]
      codex_executables = [${builtins.toJSON sharedExecutable}]
    '';

    # The invariant (allowlistInvariant, above) is stated once and enforced
    # twice, where each artifact is evaluated: as an assertion, which the
    # NixOS host target checks, and as a throw in the Home generation's own
    # builder text, which the Home-only activationPackage cannot lose (CriomOS
    # projects it out of the host target without its assertions).
    assertions = [
      {
        assertion = allowlistInvariant.holds;
        message = allowlistInvariant.message;
      }
    ];
    home.extraBuilderCommands = lib.throwIfNot allowlistInvariant.holds allowlistInvariant.message "";

    home.file = {
      # Apply by hand with v0670's meta client after comparing the full
      # SendServers family. The native executable, not its wrapper, is
      # the kernel identity checked for Codex shell-tool ancestry.
      "${lib.removePrefix "${home}/" datomDirectory}/configure-codex-send-servers.datom".text = ''
        Configure.SendServers.[ { «${native}» «${flowMcp}/bin/flow-mcp» } ]
      '';
    };
  };
}
