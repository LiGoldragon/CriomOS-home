{
  description = "CriomOS-home — home profile. Standalone home-manager flake consumed by CriomOS.";

  inputs = {
    nixpkgs.url = "github:LiGoldragon/nixpkgs?ref=main";

    # Browser automation packages only; independent of the Home package set.
    browser-tools-nixpkgs.url = "github:NixOS/nixpkgs/4d32be5ef474bfdd57d7074c70e61e1f029b62af";

    blueprint.url = "github:numtide/blueprint";
    blueprint.inputs.nixpkgs.follows = "nixpkgs";

    crane.url = "github:ipetkov/crane";

    rust-overlay.url = "github:oxalica/rust-overlay";
    rust-overlay.inputs.nixpkgs.follows = "nixpkgs";
    # Buzz Desktop uses the release toolchain, independently of Buzz core.
    buzz-desktop-rust.url = "github:oxalica/rust-overlay/f88aa8dea8f4136a0897fd7baddb3a07481f29f6";
    buzz-desktop-rust.inputs.nixpkgs.follows = "nixpkgs";

    home-manager.url = "github:nix-community/home-manager";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";

    system.url = "path:./stubs/no-system";

    prompt-relay-source = {
      url = "github:LiGoldragon/primary";
      flake = false;
    };


    # Primary's immutable Curriculum package provides the user CLI and Nexus.
    primary = {
      url = "github:LiGoldragon/primary";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flow.follows = "flow-0607";
      inputs.curriculum = {
        url = "github:LiGoldragon/Curriculum";
        flake = false;
      };
      inputs.mind-belief = {
        url = "github:LiGoldragon/mind-belief";
        flake = false;
      };
      inputs.psyche-belief = {
        url = "github:LiGoldragon/psyche-belief";
        flake = false;
      };
      inputs.field-belief = {
        url = "github:LiGoldragon/field-belief";
        flake = false;
      };

    };

    # The Curriculum the Home service runs: its Nexus and CLI are built from
    # this revision's own Cargo.nix on the build base its lock names, and the
    # CLI reads this revision's role configuration at the process boundary.
    curriculum-source.url = "github:LiGoldragon/Curriculum";

    # Stable Flow's private Curriculum; pinned independently of the shared service.
    curriculum-main.url = "github:LiGoldragon/Curriculum/f2f65d7b3cd3409933a50a031be92a66b742dd59";

    # Field monitoring script sources (modules/home/profiles/min/field-monitoring.nix).
    # core-checkup is pinned to the revision the hand-made unit ran; the Field
    # census, checkup, and 98eb43 monitor to primary main; Luna research to field main.
    core-checkup-source = {
      url = "github:LiGoldragon/primary";
      flake = false;
    };
    field-monitoring-source = {
      url = "github:LiGoldragon/primary";
      flake = false;
    };
    field-luna-research-source = {
      url = "github:LiGoldragon/field";
      flake = false;
    };

    pkgs.url = "github:LiGoldragon/CriomOS-pkgs";
    pkgs.inputs.nixpkgs.follows = "nixpkgs";
    pkgs.inputs.system.follows = "system";

    # Upstream source for the centrally overridden yt-dlp package. Keep this
    # non-flake input independently current with `nix flake update yt-dlp`.
    yt-dlp = {
      url = "github:yt-dlp/yt-dlp";
      flake = false;
    };

    horizon.url = "path:./stubs/no-horizon";

    # Capability-authorized artifact broker contract consumed by the Tailnet
    # gateway integration check. Production serving remains fail-closed in the
    # producer until a trusted peer-identity transport is configured.
    plannotator-capability.url = "github:LiGoldragon/plannotator";
    plannotator-capability.inputs.nixpkgs.follows = "nixpkgs";

    # Compositor + shell.
    niri-flake.url = "github:sodiboo/niri-flake";
    niri-flake.inputs.nixpkgs.follows = "nixpkgs";
    noctalia.url = "github:LiGoldragon/noctalia";
    noctalia.inputs.nixpkgs.follows = "nixpkgs";

    # Styling.
    stylix.url = "github:danth/stylix";
    stylix.inputs.nixpkgs.follows = "nixpkgs";

    # `substack` CLI — its own flake, exposes packages.<system>.default.
    substack-cli.url = "github:LiGoldragon/substack-cli";
    substack-cli.inputs.nixpkgs.follows = "nixpkgs";

    # `claude-answers` — recall your answers to Claude Code's questions from
    # session transcripts. Its own flake, exposes packages.<system>.default.
    claude-answers.url = "github:LiGoldragon/claude-answers";
    claude-answers.inputs.nixpkgs.follows = "nixpkgs";

    # field-clj — fail-closed, path-scoped Jujutsu commit CLI for Field.
    field-clj.url = "git+ssh://git@github.com/LiGoldragon/field-clj.git";
    field-clj.inputs.nixpkgs.follows = "nixpkgs";

    # Listener — CriomOS speech-to-text runtime for the daily dictation path.
    listener.url = "github:LiGoldragon/listener";
    listener.inputs.nixpkgs.follows = "nixpkgs";
    listener.inputs.crane.follows = "crane";

    # Harness owns parent-only flow identity claims and the user's
    # harness-daemon (the one-call usage snapshot). Home installs the pinned
    # package in the minimum profile beside the Codex and Claude clients and
    # runs the daemon from the same revision (modules/home/profiles/min/harness.nix).
    harness.url = "github:LiGoldragon/harness";
    harness.inputs.nixpkgs.follows = "nixpkgs";

    codex-harness-nexus.url = "github:LiGoldragon/codex-harness-nexus";

    # The book commands (modules/home/profiles/min/book-tools.nix), from
    # makeshift-tools main. It follows no Home input: its commands run on
    # the babashka, Chromium and ethos-zero its own lock pins and its tests
    # run against.
    makeshift-tools.url = "github:LiGoldragon/makeshift-tools";

    # Flow 0.60.7, built per crate on the build base. It follows no Home
    # input: its nixpkgs is the base's, which gives its crates the store paths
    # every repository on the base shares.
    flow-0607.url = "github:LiGoldragon/flow";

    # Flow 0.67.0 at its own place, v0670, beside every running version
    # (modules/home/profiles/min/flow-0670.nix). It follows no Home input.
    flow-0670.url = "github:LiGoldragon/flow";
    # The AgentStack daemon and its matched clients, pinned as one Flow main
    # release. The v0670 input above now supplies compatibility clients only.
    flow-0810.url = "github:LiGoldragon/flow/afc847d936ebab974145c402ada59de34bc77391";
    # flow-mcp for v0670's Claude threads, locked at 5ac537c (0.2.3), the
    # revision whose flow-mcp-signal Flow 0.67.0 serves and whose server Book
    # proved MCP-only send, receive and answer with (eulw). Only Book names
    # its file (flow-0670.nix). It follows no Home input.
    flow-mcp-0670.url = "github:LiGoldragon/flow-mcp";
    # Exact Flow 0.72.6, v0670's daemon (2sn9): the one sealed envelope,
    # tree 565bef51 under packaging/flow-b of 6934750f on the candidate branch
    # 2sn9-envelope-0.72.6. The input keeps its flow-0720 name.
    # Only its default and nexus-configure are used: v0670's clients, hook and
    # flow-mcp stay 0.67.0's (flow-0670.nix). It follows no Home input.
    flow-0720.url = "github:LiGoldragon/flow/6934750fc519c1c8eb6ab38b0fc96dd35def0efd?dir=packaging/flow-b";
    # v0670's Curriculum: the revision whose contract (signal-curriculum-nexus
    # 0712f35) Flow 0.67.0 speaks and whose Nexus reads the current beliefs,
    # with its roles, and the three belief heads its content is sealed from.
    # They follow no Home input.
    curriculum-0670.url = "github:LiGoldragon/Curriculum/682ba44a885ae28de8bcf4bf5cc3286f5aa11117";
    # The Psyche content is pinned at 06b37433593ad51a1204b56d615d550f48cb2a29
    # (tree 02738f38): ca96745b plus the whole of main, eight commits: four new modules,
    # intent/committer-conduct/0.md, intent/implementing-the-vision/0.md,
    # vision/committer-use/0.md and vision/assistance-use/0.md; three changed,
    # intent/implementer-flow/0.md, intent/narration/0.md and vision/orchestrate/0.md;
    # three renames, intent/direction to direction-conduct, intent/design-faculty to
    # design-use and vision/gathering-faculty to gathering-use; and the registry modules.datom.
    curriculum-0670-psyche = {
      url = "github:LiGoldragon/psyche-belief/06b37433593ad51a1204b56d615d550f48cb2a29";
      flake = false;
    };
    # The Mind content is pinned at d40cbf4c1d0780392a16c2a710810c6a7a94b23a
    # (tree 2d5a9468): 43d46882 plus two reviewed paths, knowledge/book/0.md
    # (the Book width rule) and knowledge/ethos/0.md (Ethos Zero 32.2.2).
    curriculum-0670-mind = {
      url = "github:LiGoldragon/mind-belief/d40cbf4c1d0780392a16c2a710810c6a7a94b23a";
      flake = false;
    };
    curriculum-0670-field = {
      url = "github:LiGoldragon/field-belief/549a890500d8eeb17948cdeb44e1cc261ea2e52d";
      flake = false;
    };

    # The build base: its Rust toolchain is the real Cargo a host carries for
    # iteration (modules/home/profiles/min/rust-iteration.nix), the one the
    # Nix builds compile with. Home overrides none of its inputs.
    base.url = "github:LiGoldragon/build-base";

    # The Energy Nexus at its place (modules/home/profiles/min/energy-nexus.nix).
    # It builds with its own pins: Home overrides none of its inputs.
    energy-nexus.url = "github:LiGoldragon/energy-nexus";

    # The Communication Nexus at its place
    # (modules/home/profiles/min/communication-nexus.nix). It builds with its
    # own pins: Home overrides none of its inputs.
    communication-nexus.url = "github:LiGoldragon/communication-nexus/3a6138f6865c36cad6f5adcc96b3f2660f06aa9f";

    # The retired messenger prototype, kept only for the Field monitors that
    # still name its hm-* commands (off unless enabled). Flows send through
    # the Flow CLI; Home installs no hm-* command.
    messenger-clj.url = "github:LiGoldragon/messenger-clj";
    messenger-clj.inputs.nixpkgs.follows = "nixpkgs";

    # The public immutable recipe owns the audited proprietary installer source;
    # this lock identifies the exact v2 status-bridge producer.
    wispr-flow-linux.url = "github:LiGoldragon/wispr-flow-linux/387f8a4a0bbd42e582af1e15dd06a54c05d95821";
    wispr-flow-linux.inputs.nixpkgs.follows = "nixpkgs";

    # `annas` — Anna's Archive book/article search + download CLI. Upstream
    # (iosifache/annas-mcp) has no flake; consumed as non-flake source and
    # built inline via buildGoModule in modules/home/profiles/med/cli-tools.nix.
    # Wrapped with gopass-driven env injection (see lore/annas/basic-usage.md).
    annas-mcp = {
      url = "github:LiGoldragon/annas-mcp";
      flake = false;
    };

    # Shared helpers (importJSON) cross-consumed with CriomOS. The
    # mkJsonMerge helper was retired in favour of hexis (below).
    criomos-lib.url = "github:LiGoldragon/CriomOS-lib";

    # Managed-mutable config reconciliation — replaces the broken
    # shallow-merge `mkJsonMerge`. Provides `hexis apply` plus an HM
    # helper at `inputs.hexis.lib.mkManagedConfig`.
    hexis.url = "github:LiGoldragon/hexis";
    hexis.inputs.nixpkgs.follows = "nixpkgs";

    # AI coding agents are owned by the local package constructors under
    # `packages/{codex,claude-code,chatgpt,claude-desktop}`. Keep independent
    # VSIX inputs versioned separately from those package derivations.
    # Herdr supplies its official tagged flake; Orca uses official Linux artifacts.
    # v0.9.5: the plain Herdr client and candidate server share this pin.
    herdr.url = "github:herdrdev/herdr/2ecf19a92fc3a7fff75b6ce3655ef04f4625ec01";
    # The Herdr 0.8.2 the Flow v0670 place pins, with its own lock, and
    # patches for its own server and PATH (modules/home/profiles/min/flow-0670.nix).
    # The input keeps its herdr-0609 name: renaming it would move its lock node.
    herdr-0609.url = "github:herdrdev/herdr/9eb521456ac0d19d3ab3d9d7cea3cca10baa8a4c";

    # Google Workspace CLI for no-MCP assistant access to Gmail, Drive,
    # Calendar, Docs, Sheets, Slides, Tasks, and People/Contacts.
    google-workspace-cli.url = "github:googleworkspace/cli";
    google-workspace-cli.inputs.nixpkgs.follows = "nixpkgs";

    # Chroma — unified visual-state daemon (theme + warmth + brightness).
    # Replaces darkman + the nightshift-* services + the brightness shell
    # wrapper. Consumed in modules/home/profiles/min/chroma.nix.
    chroma.url = "github:LiGoldragon/chroma";
    chroma.inputs.nixpkgs.follows = "nixpkgs";

    # Resident Emacs projection for Chroma's desired theme state.  Home owns
    # the concrete Ignis themes and supplies this package its exact Emacs set.
    chroma-emacs.url = "github:LiGoldragon/chroma-emacs";
    chroma-emacs.inputs.nixpkgs.follows = "nixpkgs";

    # Spirit owns the coherent daemon, judge, judge-config, and provider
    # derivation set. Home supplies paths and unit policy but never selects
    # those service component versions independently.
    spirit.url = "github:LiGoldragon/spirit";
    spirit.inputs.nixpkgs.follows = "nixpkgs";

    # Agent — retained schema-derived local provider service and CLI. It is
    # independent of the Spirit-owned judge/provider composition.
    agent.url = "github:LiGoldragon/agent";
    agent.inputs.nixpkgs.follows = "nixpkgs";
    agent.inputs.crane.follows = "crane";

    # Aggregator — local transcript/evidence recovery daemon. Pinned to the
    # audited source accepted for Home-profile deployment.
    aggregator.url = "github:LiGoldragon/aggregator";
    aggregator.inputs.nixpkgs.follows = "nixpkgs";
    aggregator.inputs.crane.follows = "crane";

    # Orchestrate Nexus — per-user path-reservation Nexus. Its executable owns
    # the default fresh Sema store and its ordinary/meta XDG sockets; Home
    # supplies lifecycle and client socket bindings without a bootstrap frame.
    orchestrate.url = "github:LiGoldragon/orchestrate";
    orchestrate.inputs.nixpkgs.follows = "nixpkgs";

    # Message — its message-mcp-send is the send server each Flow Nexus
    # version is configured with (flow-nexus-place.nix).
    message.url = "github:LiGoldragon/message";

    # Pi extension packages. Kept as flake inputs so source revisions and
    # content hashes live in flake.lock, not in package Nix code.
    pi-linkup-src = {
      type = "file";
      url = "https://registry.npmjs.org/@aliou/pi-linkup/-/pi-linkup-0.11.0.tgz";
      flake = false;
    };
    pi-utils-ui-src = {
      type = "file";
      url = "https://registry.npmjs.org/@aliou/pi-utils-ui/-/pi-utils-ui-0.5.0.tgz";
      flake = false;
    };
    # Maintained reliability fork. Its ledger records the retained local
    # acceptance behavior and validation witnesses.
    pi-subagents-src = {
      url = "github:LiGoldragon/pi-subagents-nicobailon";
      flake = false;
    };
    pi-ultra-subagents-src = {
      type = "file";
      url = "https://registry.npmjs.org/pi-ultra-subagents/-/pi-ultra-subagents-0.1.0.tgz";
      flake = false;
    };
    pi-ultra-subagents-typebox-src = {
      type = "file";
      url = "https://registry.npmjs.org/typebox/-/typebox-1.1.38.tgz";
      flake = false;
    };
    pi-continue-src = {
      type = "file";
      url = "https://registry.npmjs.org/pi-continue/-/pi-continue-0.9.3.tgz";
      flake = false;
    };
    pi-session-namer.url = "github:LiGoldragon/pi-session-namer";
    pi-session-namer.inputs.nixpkgs.follows = "nixpkgs";
    pi-web-access-src = {
      type = "file";
      url = "https://registry.npmjs.org/pi-web-access/-/pi-web-access-0.13.0.tgz";
      flake = false;
    };
    pi-web-access-mixmark-io-domino-src = {
      type = "file";
      url = "https://registry.npmjs.org/@mixmark-io/domino/-/domino-2.2.0.tgz";
      flake = false;
    };
    pi-web-access-mozilla-readability-src = {
      type = "file";
      url = "https://registry.npmjs.org/@mozilla/readability/-/readability-0.6.0.tgz";
      flake = false;
    };
    pi-web-access-boolbase-src = {
      type = "file";
      url = "https://registry.npmjs.org/boolbase/-/boolbase-1.0.0.tgz";
      flake = false;
    };
    pi-web-access-css-select-src = {
      type = "file";
      url = "https://registry.npmjs.org/css-select/-/css-select-5.2.2.tgz";
      flake = false;
    };
    pi-web-access-css-what-src = {
      type = "file";
      url = "https://registry.npmjs.org/css-what/-/css-what-6.2.2.tgz";
      flake = false;
    };
    pi-web-access-cssom-src = {
      type = "file";
      url = "https://registry.npmjs.org/cssom/-/cssom-0.5.0.tgz";
      flake = false;
    };
    pi-web-access-dom-serializer-src = {
      type = "file";
      url = "https://registry.npmjs.org/dom-serializer/-/dom-serializer-2.0.0.tgz";
      flake = false;
    };
    pi-web-access-domelementtype-src = {
      type = "file";
      url = "https://registry.npmjs.org/domelementtype/-/domelementtype-2.3.0.tgz";
      flake = false;
    };
    pi-web-access-domhandler-src = {
      type = "file";
      url = "https://registry.npmjs.org/domhandler/-/domhandler-5.0.3.tgz";
      flake = false;
    };
    pi-web-access-domutils-src = {
      type = "file";
      url = "https://registry.npmjs.org/domutils/-/domutils-3.2.2.tgz";
      flake = false;
    };
    pi-web-access-entities-src = {
      type = "file";
      url = "https://registry.npmjs.org/entities/-/entities-4.5.0.tgz";
      flake = false;
    };
    pi-web-access-html-escaper-src = {
      type = "file";
      url = "https://registry.npmjs.org/html-escaper/-/html-escaper-3.0.3.tgz";
      flake = false;
    };
    pi-web-access-htmlparser2-src = {
      type = "file";
      url = "https://registry.npmjs.org/htmlparser2/-/htmlparser2-9.1.0.tgz";
      flake = false;
    };
    pi-web-access-linkedom-src = {
      type = "file";
      url = "https://registry.npmjs.org/linkedom/-/linkedom-0.16.11.tgz";
      flake = false;
    };
    pi-web-access-nth-check-src = {
      type = "file";
      url = "https://registry.npmjs.org/nth-check/-/nth-check-2.1.1.tgz";
      flake = false;
    };
    pi-web-access-p-limit-src = {
      type = "file";
      url = "https://registry.npmjs.org/p-limit/-/p-limit-6.2.0.tgz";
      flake = false;
    };
    pi-web-access-turndown-src = {
      type = "file";
      url = "https://registry.npmjs.org/turndown/-/turndown-7.2.4.tgz";
      flake = false;
    };
    pi-web-access-uhyphen-src = {
      type = "file";
      url = "https://registry.npmjs.org/uhyphen/-/uhyphen-0.2.0.tgz";
      flake = false;
    };
    pi-web-access-unpdf-src = {
      type = "file";
      url = "https://registry.npmjs.org/unpdf/-/unpdf-1.6.2.tgz";
      flake = false;
    };
    pi-web-access-yocto-queue-src = {
      type = "file";
      url = "https://registry.npmjs.org/yocto-queue/-/yocto-queue-1.2.2.tgz";
      flake = false;
    };

    # uv2nix toolchain — turns the uv.lock under packages/browser-use into
    # a pure-Nix Python environment. browser-use's dependency closure is
    # 264 packages (several missing from nixpkgs), so a lockfile-driven
    # build is mandatory; this is the maintained pyproject-nix path.
    # Fetched over git+https rather than the github: indirection so the
    # GitHub API rate-limit doesn't gate `nix flake lock`.
    pyproject-nix.url = "git+https://github.com/pyproject-nix/pyproject.nix";
    pyproject-nix.inputs.nixpkgs.follows = "nixpkgs";
    uv2nix.url = "git+https://github.com/pyproject-nix/uv2nix";
    uv2nix.inputs.pyproject-nix.follows = "pyproject-nix";
    uv2nix.inputs.nixpkgs.follows = "nixpkgs";
    pyproject-build-systems.url = "git+https://github.com/pyproject-nix/build-system-pkgs";
    pyproject-build-systems.inputs.pyproject-nix.follows = "pyproject-nix";
    pyproject-build-systems.inputs.uv2nix.follows = "uv2nix";
    pyproject-build-systems.inputs.nixpkgs.follows = "nixpkgs";

    # Emacs — replaces legacy pkdjz/mkEmacs. Planned split.
    #   criomos-emacs.url = "github:LiGoldragon/CriomOS-emacs";
    #   criomos-emacs.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs =
    inputs:
    let
      coreModule = bp.homeModules.default;
      horizon = inputs.horizon.horizon;
      lib = inputs.nixpkgs.lib;
      packageOverlays = [
        inputs.pkgs.inputs.nix-vscode-extensions.overlays.default
      ]
      ++ (import ./overlays { inherit inputs; });
      pkgs = inputs.pkgs.pkgs.extend (lib.composeManyExtensions packageOverlays);
      # Blueprint's default package set deliberately has no unfree policy.
      # Keep the producer's proprietary package allowance explicit and narrow:
      # only the owned AI derivations and the declared archive extractor may pass
      # package metadata evaluation. This set is used only to construct the local
      # package outputs; it does not alter the profile-wide package policy.
      claudeAcpRelease = builtins.fromJSON (builtins.readFile ./owned-agents/claude-agent-acp/release.json);
      ownedUnfreeNames = [
        "claude-code"
        claudeAcpRelease.name
        "claude-desktop"
        "chatgpt"
        "chatgpt-unwrapped"
        "unrar"
        "android-sdk-platform-tools"
      ];
      ownedUnfreePredicate = package: lib.elem (lib.getName package) ownedUnfreeNames;
      # Blueprint constructs its auto-imported package/check graph before it
      # hands control back to this flake. Give that functor the same narrow
      # policy used by the explicit Home outputs, so its four owned package
      # domains see the intended metadata without making unrelated unfree
      # packages available.
      bp = inputs.blueprint {
        inherit inputs;
        systems = [
          "x86_64-linux"
          "aarch64-linux"
        ];
        nixpkgs = {
          config.allowUnfreePredicate = ownedUnfreePredicate;
          overlays = packageOverlays;
        };
      };
      # Blueprint's `pkgs` is native to the current evaluation system.  Manual
      # checks for the other published systems must use the corresponding
      # CriomOS-pkgs universe (including its open-vsx overlay), then receive
      # Home's package overlays on top of that exact set.
      mkCriomOSPkgsForSystem =
        targetSystem:
        let
          criomOSPkgs = import "${inputs.pkgs}/flake.nix" {
            self = inputs.pkgs;
            nixpkgs = inputs.nixpkgs;
            system = {
              system = targetSystem;
            };
            nix-vscode-extensions = inputs.pkgs.inputs.nix-vscode-extensions;
          };
        in
        criomOSPkgs.pkgs.extend (lib.composeManyExtensions packageOverlays);
      checkPkgsForSystem =
        targetSystem:
        if targetSystem == pkgs.stdenv.hostPlatform.system then
          pkgs
        else
          mkCriomOSPkgsForSystem targetSystem;
      ownedPackagesForSystem =
        system:
        let
          ownedPkgs = import inputs.nixpkgs {
            inherit system;
            config.allowUnfreePredicate = ownedUnfreePredicate;
            overlays = packageOverlays;
          };
          ownedAgentPackages = import ./lib/owned-agent-packages.nix {
            pkgs = ownedPkgs;
            inherit inputs;
            chatgptCommandLineArgs = "--ozone-platform=wayland";
          };
          basePackages = {
            codex = ownedAgentPackages.codexPackage;
            codex-next = ownedPkgs.callPackage ./owned-agents/codex-next { };
            claude-code = ownedAgentPackages.claudeCodePackage;
            codex-plain = ownedPkgs.callPackage ./owned-agents/codex-plain {};
            codex-plain-flow-client = (ownedPkgs.callPackage ./owned-agents/codex-plain {}).flowClient;
          };
        in
        basePackages
        // lib.optionalAttrs (builtins.hasAttr system claudeAcpRelease.assets) {
          ${claudeAcpRelease.name} = import ./owned-agents/claude-agent-acp {
            pkgs = ownedPkgs;
            release = claudeAcpRelease;
          };
        }
        //
          lib.optionalAttrs (ownedAgentPackages ? chatgptPackage && ownedAgentPackages ? claudeDesktopPackage)
            {
              chatgpt = ownedAgentPackages.chatgptPackage;
              claude-desktop = ownedAgentPackages.claudeDesktopPackage;
            };
      ownedPackageSystems = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];
      desktopAppSupported =
        system:
        let
          packages = ownedPackagesForSystem system;
        in
        packages ? chatgpt && packages ? claude-desktop;
      projectPackages = builtins.mapAttrs (
        system: packages:
        let
          systemPackages =
            if lib.elem system ownedPackageSystems then packages // ownedPackagesForSystem system else packages;
        in
        systemPackages
        // (import ./lib/buzz {
          pkgs = inputs.nixpkgs.legacyPackages.${system};
          rustOverlay = inputs.rust-overlay;
          desktopRustOverlay = inputs.buzz-desktop-rust;
          includeInfrastructure = true;
        })
      ) bp.packages;
      blueprintGeneratedChecks =
        system:
        lib.mapAttrs' (packageName: package: {
          name = "pkgs-${packageName}";
          value = package;
        }) (projectPackages.${system} or { })
        // lib.mapAttrs' (devshellName: devshell: {
          name = "devshell-${devshellName}";
          value = devshell;
        }) (bp.devShells.${system} or { });
      packageCheckNames =
        system:
        builtins.listToAttrs (
          map (packageName: {
            name = "pkgs-${packageName}";
            value = true;
          }) (builtins.attrNames (projectPackages.${system} or { }))
        );
      # Blueprint imports every check under ./checks with its own package set
      # before this flake can filter it. Checks that need the Home package set
      # live under ./gates and are called explicitly in projectChecks below.
      # Select package checks from the actual owned package outputs rather
      # than a shared architecture predicate.
      derivationChecks = builtins.mapAttrs (
        _system: checks:
        if desktopAppSupported _system then
          lib.filterAttrs (
            name: value:
            lib.isDerivation value
            && (!lib.hasPrefix "pkgs-" name || builtins.hasAttr name (packageCheckNames _system))
          ) checks
        else
          blueprintGeneratedChecks _system
      ) (bp.checks or { });
      projectChecks = builtins.mapAttrs (
        _system: checks:
        let
          checkPkgs = checkPkgsForSystem _system;
        in
        checks
        // {
          chroma-datom-config = checkPkgs.callPackage ./checks/chroma-datom-config { inherit inputs; };
          chroma-emacs-resident = checkPkgs.callPackage ./checks/chroma-emacs-resident { inherit inputs; };
          nmtui-theme = checkPkgs.callPackage ./checks/nmtui-theme { };
          horizon-user-projection = checkPkgs.callPackage ./checks/horizon-user-projection { };
          default-opener = checkPkgs.callPackage ./checks/default-opener { inherit inputs; };
          listener-dictation-bindings = checkPkgs.callPackage ./checks/listener-dictation-bindings {
            inherit inputs;
          };
          listener-level-widget = checkPkgs.callPackage ./checks/listener-level-widget { };
          active-network-widget = checkPkgs.callPackage ./checks/active-network-widget { };
          zoekt-index-offload = checkPkgs.callPackage ./checks/zoekt-index-offload { inherit inputs; };
          solar-time-widget = checkPkgs.callPackage ./checks/solar-time-widget { };
          keyboard-layout-policy = checkPkgs.callPackage ./checks/keyboard-layout-policy { inherit inputs; };
          emacs-rust-analyzer-autostart = checkPkgs.callPackage ./checks/emacs-rust-analyzer-autostart { };
          editor-heavy-autostart = checkPkgs.callPackage ./checks/editor-heavy-autostart { };
          rust-toolchain = checkPkgs.callPackage ./checks/rust-toolchain { inherit inputs; };
          leta = checkPkgs.callPackage ./checks/leta { inherit inputs; };
          no-easyeffects = checkPkgs.callPackage ./checks/no-easyeffects { };
          ghostty-primary-selection = checkPkgs.callPackage ./checks/ghostty-primary-selection {
            inherit inputs;
          };
          terminal-oom-policy = checkPkgs.callPackage ./checks/terminal-oom-policy { inherit inputs; };
          bird-home-isolation = checkPkgs.callPackage ./checks/bird-home-isolation { inherit inputs; };
          harness-user-service = checkPkgs.callPackage ./checks/harness-user-service { inherit inputs; };
          desktop-shell-launch = checkPkgs.callPackage ./checks/desktop-shell-launch { inherit inputs; };
          chatgpt-voice-niri-rule = checkPkgs.callPackage ./checks/chatgpt-voice-niri-rule {
            inherit inputs;
          };
          wispr-flow-profile-tier = checkPkgs.callPackage ./checks/wispr-flow-profile-tier {
            inherit inputs;
          };
          wispr-status-widget = checkPkgs.callPackage ./checks/wispr-status-widget { inherit inputs; };
          wispr-status-niri-rule = checkPkgs.callPackage ./checks/wispr-status-niri-rule { inherit inputs; };
          noctalia-settings-composition = checkPkgs.callPackage ./checks/noctalia-settings-composition {
            inherit inputs;
          };
          nix-profile-compatibility = checkPkgs.callPackage ./checks/nix-profile-compatibility { };
          home-profile-absence = checkPkgs.callPackage ./checks/home-profile-absence {
            inherit inputs;
          };
          pi-models-import = checkPkgs.callPackage ./checks/pi-models-import { };
          bitwarden-availability = checkPkgs.callPackage ./checks/bitwarden-availability { };
          dolthub-create-database = checkPkgs.callPackage ./checks/dolthub-create-database { };
          orchestrate-service-path = checkPkgs.callPackage ./checks/orchestrate-service-path {
            inherit inputs;
          };
          orchestrate-client-place = checkPkgs.callPackage ./checks/orchestrate-client-place {
            inherit inputs;
          };
          remote-build-command-guard = checkPkgs.callPackage ./checks/remote-build-command-guard {
            inherit inputs;
          };
          flow-message-next = checkPkgs.callPackage ./checks/flow-message-next { inherit inputs; };
          herdr-toast-delivery = checkPkgs.callPackage ./checks/herdr-toast-delivery { inherit inputs; };
          herdr-agent-executable = checkPkgs.callPackage ./checks/herdr-agent-executable { inherit inputs; };
          herdr-codex-tui = checkPkgs.callPackage ./gates/herdr-codex-tui { inherit inputs; };
          herdr-codex-integration = checkPkgs.callPackage ./checks/herdr-codex-integration {
            inherit inputs;
          };
          herdr-server = checkPkgs.callPackage ./checks/herdr-server { inherit inputs; };
          field-monitoring = checkPkgs.callPackage ./checks/field-monitoring { inherit inputs; };
          flow-heartbeat = checkPkgs.callPackage ./checks/flow-heartbeat { inherit inputs; };
          flow-agent-stack = checkPkgs.callPackage ./checks/flow-agent-stack { inherit inputs; };
          book-tools = checkPkgs.callPackage ./checks/book-tools { inherit inputs; };
          ethos-zero-budget = checkPkgs.callPackage ./checks/ethos-zero-budget { inherit inputs; };
          gws = checkPkgs.callPackage ./checks/gws { inherit inputs; };
          playwright-cli = checkPkgs.callPackage ./checks/playwright-cli { };
          plannotator = checkPkgs.callPackage ./checks/plannotator { };
          spirit-deployment = checkPkgs.callPackage ./checks/spirit-deployment { inherit inputs; };
          flow-id = checkPkgs.callPackage ./checks/flow-id { inherit inputs; };
          unison = checkPkgs.callPackage ./checks/unison { inherit inputs; };
          aggregator-deployment = checkPkgs.callPackage ./checks/aggregator-deployment { inherit inputs; };
          owned-agent-updater = checkPkgs.callPackage ./checks/owned-agent-updater { inherit inputs; };
          context-skills-singleton-layout =
            checkPkgs.callPackage ./checks/context-skills-singleton-layout { };
          context-skills-activation = checkPkgs.callPackage ./checks/context-skills-activation { inherit inputs; };
          codex-release-manifest = checkPkgs.callPackage ./checks/codex-release-manifest { };
          bird-codex-selection = checkPkgs.callPackage ./checks/bird-codex-selection { inherit inputs; };
          opencode-harness = checkPkgs.callPackage ./checks/opencode-harness { inherit inputs; };
          harness-client-startup = checkPkgs.callPackage ./gates/harness-client-startup { inherit inputs; };
          system-projection-boundary = checkPkgs.callPackage ./checks/system-projection-boundary { };
          main-contract-pins = checkPkgs.callPackage ./checks/main-contract-pins {
            inherit inputs;
          };
          codex-remote = checkPkgs.callPackage ./gates/codex-remote { };
          codex-native-thread = checkPkgs.callPackage ./gates/codex-native-thread { inherit inputs; };
          claude-native-session = checkPkgs.callPackage ./gates/claude-native-session { inherit inputs; };
          codex-artifact-gateway = checkPkgs.callPackage ./checks/codex-artifact-gateway { };
          codex-plain = checkPkgs.callPackage ./checks/codex-plain {};
          codex-harness-nexus = checkPkgs.callPackage ./checks/codex-harness-nexus { inherit inputs; };
          codex-artifact-gateway-module = checkPkgs.callPackage ./checks/codex-artifact-gateway-module {
            inherit inputs;
          };
          codex-artifact-gateway-integration =
            checkPkgs.callPackage ./checks/codex-artifact-gateway-integration
              {
                inherit inputs;
              };
          yt-dlp = checkPkgs.callPackage ./checks/yt-dlp {
            inherit inputs;
            homePkgs = checkPkgs;
          };
        }
        // lib.optionalAttrs (desktopAppSupported _system) {
          claude-desktop-launcher-linkage = checkPkgs.callPackage ./gates/claude-desktop-launcher-linkage {
            inherit inputs;
          };
          desktop-app-support = checkPkgs.callPackage ./gates/desktop-app-support {
            inherit inputs;
          };
          claude-desktop-label-separation = checkPkgs.callPackage ./gates/claude-desktop-label-separation {
            inherit inputs;
          };
        }
        // lib.optionalAttrs (_system == "x86_64-linux") {
          ai-agent-launch-orchestration = checkPkgs.callPackage ./gates/ai-agent-launch-orchestration {
            inherit inputs;
          };
          codex-next = checkPkgs.callPackage ./checks/codex-next { inherit inputs; };
        }
      ) derivationChecks;

      horizonUser = import ./lib/horizon-user.nix { inherit lib; };
      homeUsers = horizonUser.usersByName horizon.users;

      mkHomeConfiguration =
        userName: user:
        inputs.home-manager.lib.homeManagerConfiguration {
          inherit pkgs;
          extraSpecialArgs = {
            inherit horizon user;
            ownedAgentPackages = import ./lib/owned-agent-packages.nix {
              inherit pkgs inputs;
              chatgptCommandLineArgs = "--ozone-platform=wayland";
            };
          };
          modules = [
            inputs.self.homeModules.default
            (
              { lib, ... }:
              {
                nixpkgs.overlays = lib.mkForce pkgs.overlays;
                home.username = userName;
                home.homeDirectory = "/home/${userName}";
                home.stateVersion = "26.05";
              }
            )
          ];
        };
      guardedHomeConfigurations = lib.mapAttrs' (
        userName: user:
        lib.nameValuePair "${userName}-remote-build-guard" (
          (mkHomeConfiguration userName user).extendModules {
            modules = [ { criomosHome.remoteBuildCommandGuard.enable = true; } ];
          }
        )
      ) homeUsers;
    in
    bp
    // {
      packages = projectPackages;
      checks = projectChecks;
      horizonUsersByName = horizonUser.usersByName;
      apps = builtins.mapAttrs (system: _: bp.apps.${system} or { }) projectPackages;

      # Consumers need the exact overlay-applied package set without forcing a
      # standalone Home configuration.  A concrete user projection can supply
      # required per-user policy that the generic Home output deliberately
      # cannot know.
      legacyPackages.${pkgs.stdenv.hostPlatform.system} = pkgs;

      homeConfigurations = (builtins.mapAttrs mkHomeConfiguration homeUsers) // guardedHomeConfigurations;

      # Wrap blueprint's auto-discovered homeModules.default so that:
      # (1) upstream homeModules from CriomOS-home's own flake inputs
      #     (stylix, niri-flake, noctalia) are imported, exposing their
      #     option paths to the modules that consume them;
      # (2) the `inputs` arg seen inside our home modules is OUR flake's
      #     inputs, not whatever the consumer passed via extraSpecialArgs.
      # This is the architecture fix for the home-tcj wire-up — see
      # /home/li/git/CriomOS/reports/0019.
      homeModules.default =
        { lib, pkgs, ... }:
        {
          imports = [
            coreModule
            inputs.stylix.homeModules.stylix
            inputs.niri-flake.homeModules.config
            inputs.noctalia.homeModules.default
          ];
          # programs.noctalia is declared by the noctalia flake's module;
          # Home Manager's own declaration of it is left out.
          disabledModules = [ "programs/noctalia" ];
          # mkForce because the consumer (e.g. CriomOS userHomes.nix)
          # also passes its own `inputs` via extraSpecialArgs, which
          # would otherwise win the priority race.
          _module.args.inputs = lib.mkForce inputs;
          # Use nixpkgs niri (v26.04) instead of niri-flake's niri-stable
          # (v25.08).  niri-flake's niri-unstable in the current lock is
          # from July 2025 (pre-v26.04); nixpkgs already carries v26.04
          # which includes the DMA-buffer leak fix from PR #3404.
          programs.niri.package = lib.mkForce pkgs.niri;
          _module.args.criomos-lib = lib.mkForce inputs.criomos-lib.lib;
          _module.args.constants = lib.mkForce inputs.criomos-lib.lib.constants;
          _module.args.rustToolchain =
            lib.mkForce
              inputs.self.packages.${pkgs.stdenv.hostPlatform.system}.rust-toolchain;
          # Resolve the hexis binary once here so consumers don't repeat
          # `inputs.hexis.packages.${pkgs.stdenv.hostPlatform.system}.default`
          # at every call site.
          _module.args.hexis = lib.mkForce inputs.hexis.packages.${pkgs.stdenv.hostPlatform.system}.default;
          _module.args.ownedAgentPackages = lib.mkForce (
            import ./lib/owned-agent-packages.nix {
              inherit pkgs inputs;
              chatgptCommandLineArgs = "--ozone-platform=wayland";
            }
          );
        };
    };
}
