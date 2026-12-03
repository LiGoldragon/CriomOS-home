# Codex tools inherit the app-server's PATH, not the Herdr pane's.
# v0670's seats use the shared Codex home; its private server stays inactive.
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
  codexHome = "${home}/.codex-v0670";
  socket = "${codexHome}/app-server.sock";
  native = "${config.criomosHome.codexNextCandidate.package}/bin/codex";
  path = lib.concatStringsSep ":" config.criomosHome.isolatedRoots.v0670.path;
  client = pkgs.writeShellApplication {
    name = "codex-v0670";
    text = ''
      export CODEX_HOME=${lib.escapeShellArg codexHome}
      export PATH=${lib.escapeShellArg path}
      export __NIXOS_SET_ENVIRONMENT_DONE=1
      exec ${native} "$@"
    '';
  };
  executable = "${client}/bin/codex-v0670";
  # v0670's Codex seats, TUI and proxy, run on the one authenticated home
  # of the shared app-server (codex-next-candidate.nix), as v0609's do; no
  # login of their own. Its PATH is v0670's, so anything the TUI spawns
  # reaches v0670. It runs the Codex that app-server runs.
  candidate = config.criomosHome.codexNextCandidate;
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
  authReady = pkgs.writeShellApplication {
    name = "codex-v0670-auth-ready";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      home=${lib.escapeShellArg codexHome}
      auth="$home/auth.json"
      fail() { echo "Codex v0670: a private, owner-provisioned auth.json is required" >&2; exit 1; }
      uid=$(id -u)
      [ -d "$home" ] && [ ! -L "$home" ] || fail
      [ -f "$auth" ] && [ ! -L "$auth" ] || fail
      [ "$(stat -c '%u:%a' -- "$home")" = "$uid:700" ] || fail
      [ "$(stat -c '%u:%a' -- "$auth")" = "$uid:600" ] || fail
    '';
  };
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
    enable = lib.mkEnableOption "the independent Codex app-server for Flow v0670";
    models = lib.mkOption {
      type = lib.types.listOf (lib.types.strMatching "[A-Za-z0-9._-]+");
      # As v0670 serves them live, in its order.
      default = [
        "gpt-6-luna"
        "gpt-6.2-sol"
        "gpt-6.2-astra"
      ];
      description = "Exact native models served from v0670's dedicated Codex endpoint.";
    };
  };

  config = lib.mkIf (flow.enable && cfg.enable) {
    criomosHome.ownedDirectories.absolute = [ codexHome ];
    # The endpoint is the shared app-server's: its home and control socket
    # come from the one candidate option, as the wrapper's CODEX_HOME does.
    criomosHome.flow0670.nexusConfiguration.codexEndpoints.next = {
      home = candidate.homeDirectory;
      clientPath = sharedExecutable;
      controlSocketPath = candidate.socket;
      models = cfg.models;
    };

    # The private server, on ~/.codex-v0670 under its own wrapper, stays
    # declared and inactive while that home holds no auth.json.
    systemd.user.services.codex-app-server-v0670 = {
      Unit = {
        Description = "Codex app-server for Flow v0670";
        ConditionPathExists = "${codexHome}/auth.json";
        # As v0609's server (codex-next.nix): it holds the running v0670
        # Codex sessions, so an activation never restarts it.
        X-SwitchMethod = "keep-old";
      };
      Service = {
        WorkingDirectory = flow.nexusConfiguration.sourceRoot;
        ExecStartPre = "${authReady}/bin/codex-v0670-auth-ready";
        ExecStart = lib.escapeShellArgs [
          executable
          "app-server"
          "--listen"
          "unix://${socket}"
        ];
        UMask = "0077";
        # Stopping it leaves the sessions running; it is never restarted on
        # its own or by an activation.
        KillMode = "process";
        Restart = "no";
      };
      Install.WantedBy = [ "default.target" ];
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
