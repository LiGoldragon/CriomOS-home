{
  config,
  inputs,
  lib,
  pkgs,
  user,
  ...
}:
let
  cfg = config.criomosHome.flow;
  buildGuard = config.criomosHome.remoteBuildCommandGuard;
  system = pkgs.stdenv.hostPlatform.system;
  # The Flow build the running Nexus runs. Its executable carries the
  # configuration a new, unconfigured store opens with.
  runtime = inputs.flow.lib.${system}.mkFlowPackage {
    defaultConfiguration = {
      sourceRoot = "${config.home.homeDirectory}/primary";
      runtimeDirectory = cfg.curriculumRuntimeDirectory;
      stableCodex = {
        clientPath = pathOnly "${config.criomosHome.herdr.stableCodexClientPackage}/bin/codex-stable-flow-client";
        home = "${config.home.homeDirectory}/.codex-next";
        controlSocketPath = "${config.home.homeDirectory}/.codex-next/app-server-control/app-server-control.sock";
        roster = [
          "gpt-5.6-sol"
          "gpt-5.6-luna"
        ];
      };
      nextCodex = {
        clientPath = pathOnly "${config.criomosHome.codexNextCandidate.clientPackage}/bin/codex-next-flow-client";
        home = nextCodexHome;
        controlSocketPath = "${nextCodexHome}/app-server-control/app-server-control.sock";
        roster = [
          "gpt-6.1-sol"
          "gpt-6-sol"
          "gpt-6-luna"
          "gpt-6-astra"
        ];
      };
      harnessProfiles = [
        {
          harnessKind = "Claude";
          commandSigils = [
            "/"
            "!"
            "#"
          ];
          interruptKeys = [
            "esc"
            "esc"
          ];
          submitKeys = [ "enter" ];
        }
        {
          harnessKind = "Codex";
          commandSigils = [
            "/"
            "!"
          ];
          interruptKeys = [ "esc" ];
          submitKeys = [ ];
        }
      ];
      metaAspects = [ "Psyche" ];
    };
  };
  # The clients are named as paths, not build inputs: Home keeps them alive
  # through Herdr, and the Flow build stays the one the witness built.
  pathOnly = builtins.unsafeDiscardStringContext;
  nextCodexHome = "${config.home.homeDirectory}/.codex-next-${config.criomosHome.codexNextCandidate.hash}";
  deployment = pkgs.callPackage ../../../../packages/flow-deployment {
    inherit inputs runtime;
    inherit (cfg) stateDirectory solModel;
  };
  sizeAtLeast = (import ../../../../lib/horizon-user.nix { inherit lib; }).sizeAtLeast user.size;
  contextDeploy = pkgs.callPackage ../../../../packages/context-deploy {
    hostDeploy = cfg.landingDeployRequest;
  };
  # The approval pipeline: the Nexus watches the context repository's main
  # and deploys every landing through context-deploy.
  landingWatch =
    if cfg.landingRepository == null then
      "None"
    else
      "Some.{ ${cfg.landingRepository} ${contextDeploy}/bin/context-deploy }";
in
{
  options.criomosHome.flow = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = config.home.username == "li";
    };
    stateDirectory = lib.mkOption {
      type = lib.types.strMatching "flow-[a-zA-Z0-9-]+";
      default = "flow-harnessflags";
      description = "Declared Flow store directory; previous cohorts remain untouched.";
    };
    runtimeDirectory = lib.mkOption {
      type = lib.types.strMatching "flow[a-zA-Z0-9-]*";
      default = "flow-harnessflags";
      description = "Directory under $XDG_RUNTIME_DIR holding the Nexus's flow.sock and flow-meta.sock.";
    };
    curriculumRuntimeDirectory = lib.mkOption {
      type = lib.types.str;
      default = "/run/user/1001/flow40-rt";
      description = "Runtime directory whose curriculum/curriculum.sock a new, unconfigured store reaches Curriculum at.";
    };
    presentationPrompt = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = "${config.home.homeDirectory}/primary/flows/e3c8c1/presentation-role.md";
      description = "File the Nexus reads as FLOW_CORE_PRESENTATION_PROMPT; null sets none.";
    };
    solModel = lib.mkOption {
      type = lib.types.enum [
        "gpt-6-sol"
        "gpt-6.1-sol"
      ];
      default = "gpt-6.1-sol";
    };
    package = lib.mkOption {
      type = lib.types.nullOr lib.types.package;
      default = runtime;
    };
    landingRepository = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "Checkout whose main commits are landings the Flow Nexus deploys; null runs no approval pipeline (the default).";
    };
    landingDeployRequest = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "The lojix-meta deploy that carries a landing to this node: the Deploy of the Home (or host) that serves the context, @CRIOMOS_REVISION@ standing for the CriomOS revision; null refuses every landing before anything is pinned.";
    };
  };
  config = lib.mkIf (sizeAtLeast "Min" && cfg.enable) {
    assertions = [
      {
        assertion = cfg.package == runtime;
        message = "Flow CLI and Nexus must use the single declared Flow package";
      }
    ];
    home.packages = [ deployment ];
    # Flow refreshes a flow past its model's threshold when it rests, so
    # no harness compacts a resting flow. Claude Code compacts an idle
    # session of 200,000 tokens or more as its prompt cache nears expiry;
    # this turns that off for every Claude session. Its remaining automatic
    # compaction is at the window less 33,000 tokens.
    home.activation.claudeLeavesRestToFlow = inputs.hexis.lib.mkManagedConfig {
      inherit lib pkgs;
      hexis = inputs.hexis.packages.${system}.default;
      file = "$HOME/.claude/settings.json";
      declared.idleCompaction = false;
      modes."/idleCompaction" = "always";
    };
    # The Flow this generation runs must open the store the running Nexus
    # holds: Flow's store refuses a Flow older than what it holds, and a
    # Nexus that cannot open it fails at every start. The check opens a
    # private copy, before anything of this generation is linked.
    home.activation.flowOpensItsStore = lib.hm.dag.entryBefore [ "writeBoundary" ] ''
      ${runtime}/bin/flow-store-check '{ ${config.home.homeDirectory}/.local/state/${cfg.stateDirectory}/flow.sema }'
    '';
    systemd.user.services.flow-nexus = {
      Unit.Description = "Flow Nexus";
      Service = {
        Type = "simple";
        WorkingDirectory = "%h";
        # The Nexus inherits the user manager's PATH; the build guard, when
        # on, is put ahead of it.
        Environment =
          lib.optional buildGuard.enable "PATH=${buildGuard.directory}:%h/.local/bin:/run/wrappers/bin:/run/current-system/sw/bin:/nix/var/nix/profiles/default/bin:/etc/profiles/per-user/%u/bin:%h/.nix-profile/bin"
          ++ lib.optional (
            cfg.presentationPrompt != null
          ) "FLOW_CORE_PRESENTATION_PROMPT=${cfg.presentationPrompt}";
        ExecStart = "${runtime}/bin/flow-nexus \"{ «%t/${cfg.runtimeDirectory}/flow.sock» «%t/${cfg.runtimeDirectory}/flow-meta.sock» «%h/.local/state/${cfg.stateDirectory}/flow.sema» ${landingWatch} }\"";
        Restart = "on-failure";
        RestartSec = "100ms";
      };
      Install.WantedBy = [ "default.target" ];
    };
  };
}
