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
  system = pkgs.stdenv.hostPlatform.system;
  runtime = inputs.flow.packages.${system}.default.overrideAttrs (_: { doCheck = false; });
  # The Flow build the Nexus unit runs. Its executable carries the
  # configuration a new, unconfigured store opens with.
  nexusRuntime = inputs.flow-nexus.lib.${system}.mkFlowPackage {
    defaultConfiguration = {
      sourceRoot = "${config.home.homeDirectory}/primary";
      runtimeDirectory = cfg.nexus.curriculumRuntimeDirectory;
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
  # The profile's flow, flow-meta and flow-hook are the Nexus's build, so
  # they speak its vocabulary and reach it at their default sockets.
  deployment = pkgs.callPackage ../../../../packages/flow-deployment {
    inherit inputs;
    runtime = cfg.package;
    inherit (cfg) stateDirectory solModel;
  };
  # A directory flows were launched against before the Nexus answered at
  # the CLIs' default sockets becomes a link to the sockets' directory.
  # A directory something still listens in is left in place.
  linkRuntimeDirectory = pkgs.writeShellScript "flow-nexus-link-runtime-directory" ''
    set -eu
    link="$1"
    target="$2"
    ${pkgs.coreutils}/bin/mkdir -p "$target"
    ${pkgs.coreutils}/bin/chmod 700 "$target"
    if [ -L "$link" ]; then
      if [ "$(${pkgs.coreutils}/bin/readlink "$link")" = "$target" ]; then exit 0; fi
      echo "unexpected link: $link -> $(${pkgs.coreutils}/bin/readlink "$link")" >&2
      exit 1
    fi
    if [ -d "$link" ]; then
      listening=$(${pkgs.gawk}/bin/awk -v prefix="$link/" \
        '$4 == "00010000" && index($8, prefix) == 1 { print $8 }' /proc/self/net/unix)
      if [ -n "$listening" ]; then
        echo "a socket still listens in $link: $listening" >&2
        exit 1
      fi
      for entry in "$link"/* "$link"/.[!.]*; do
        [ -e "$entry" ] || [ -L "$entry" ] || continue
        [ -S "$entry" ] || { echo "unexpected non-socket in $link: $entry" >&2; exit 1; }
        ${pkgs.coreutils}/bin/rm -f "$entry"
      done
      ${pkgs.coreutils}/bin/rmdir "$link"
    elif [ -e "$link" ]; then
      echo "unexpected non-directory at $link" >&2
      exit 1
    fi
    ${pkgs.coreutils}/bin/ln -s "$target" "$link"
  '';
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
      default = "flow-042-next";
      description = "Declared Flow store directory; previous cohorts remain untouched.";
    };
    nexus = {
      stateDirectory = lib.mkOption {
        type = lib.types.strMatching "flow-[a-zA-Z0-9-]+";
        default = "flow-harnessflags";
        description = "Store directory under ~/.local/state the Nexus unit opens.";
      };
      runtimeDirectory = lib.mkOption {
        type = lib.types.strMatching "flow[a-zA-Z0-9-]*";
        default = "flow";
        description = "Directory under $XDG_RUNTIME_DIR holding the Nexus's flow.sock and flow-meta.sock; flow is where the Flow CLIs look when no socket is named.";
      };
      linkedRuntimeDirectories = lib.mkOption {
        type = lib.types.listOf (lib.types.strMatching "flow[a-zA-Z0-9-]*");
        default = [ "flow-harnessflags" ];
        description = "Directories under $XDG_RUNTIME_DIR made links to runtimeDirectory before the Nexus starts, for flows launched against them.";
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
    };
    solModel = lib.mkOption {
      type = lib.types.enum [
        "gpt-6-sol"
        "gpt-6.1-sol"
      ];
      default = "gpt-6.1-sol";
    };
    package = lib.mkOption {
      type = lib.types.package;
      default = nexusRuntime;
      description = "The Flow build the profile's CLIs and the Nexus unit run.";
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
    # This activation installs the promoted unit definitions while the occupied
    # transient cohort keeps running. A later quiet-hours activation adopts the
    # definitions through sd-switch.
    systemd.user.startServices = false;
    assertions = [
      {
        assertion = cfg.package == nexusRuntime;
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
    systemd.user.services.flow-nexus-next-0420 = {
      Unit = {
        Description = "Flow Nexus 0.42 stable";
        # The transition cohort remains restartable, but may never share the
        # redb writer with the canonical cohort.
        Conflicts = [ "flow-nexus.service" ];
      };
      Service = {
        Type = "simple";
        Environment = [
          "FLOW_CORE_PRESENTATION_PROMPT=%h/primary/flows/e3c8c1/presentation-role.md"
        ];
        WorkingDirectory = "%h";
        ExecStart = "${runtime}/bin/flow-nexus \"{ «%t/flow-042-next/flow.sock» «%t/flow-042-next/flow-meta.sock» «%h/.local/state/${cfg.stateDirectory}/flow.sema» ${landingWatch} }\"";
        Restart = "on-failure";
        RestartSec = "100ms";
      };
    };

    # The Nexus: the configured Flow build on its own store and sockets.
    systemd.user.services.flow-nexus = {
      Unit.Description = "Flow Nexus";
      Service = {
        Type = "simple";
        WorkingDirectory = "%h";
        Environment = lib.optional (
          cfg.nexus.presentationPrompt != null
        ) "FLOW_CORE_PRESENTATION_PROMPT=${cfg.nexus.presentationPrompt}";
        ExecStartPre = map (
          directory: "${linkRuntimeDirectory} %t/${directory} %t/${cfg.nexus.runtimeDirectory}"
        ) cfg.nexus.linkedRuntimeDirectories;
        ExecStart = "${cfg.package}/bin/flow-nexus \"{ «%t/${cfg.nexus.runtimeDirectory}/flow.sock» «%t/${cfg.nexus.runtimeDirectory}/flow-meta.sock» «%h/.local/state/${cfg.nexus.stateDirectory}/flow.sema» ${landingWatch} }\"";
        Restart = "on-failure";
        RestartSec = "100ms";
      };
      Install.WantedBy = [ "default.target" ];
    };
  };
}
