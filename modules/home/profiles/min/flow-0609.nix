# Flow 0.60.9 beside the writer at main, at a place of its own, v0609, alone.
# It runs in the user manager's environment: the user's HOME and XDG roots,
# its place file at $XDG_CONFIG_HOME/nexus/v0609, its Runtime and State
# declared with the other places, and a PATH of its own (toolPath). It
# drives its own Herdr server, session v0609, also in the user manager's
# environment, and composes through its own Curriculum, the one its flake
# pins.
# It reaches no unit, socket, directory or link of the incumbent, and falls
# back to none. The bare flow and flow-meta are its own place clients
# (flowCurrent, below, linked by flow-current.nix).
#
# Its Memory starts unconfigured. Home renders its one initial request,
# Configure.Nexus, whole, from the options of nexusConfiguration: SourceRoot,
# the stable and next Codex endpoints, the harness profiles, the meta
# aspects, the Message path and binary, CurriculumNexusPath (this
# Curriculum's socket), Lease, the presentation prompt, HerdrSessionName
# (v0609) and HerdrConfigRoot (the user's configuration home, where the
# session's server places its sockets). A Memory configured earlier with
# another root is given this one by the same request, sent again whole. Flow sets
# XDG_CONFIG_HOME from HerdrConfigRoot on its Herdr child commands only; the
# daemon's own environment names no Herdr root, so the session is found from
# the request or not at all.
#
# The request is written at every activation (the Curriculum socket lies
# under the user's runtime directory, which no declaration holds) to
# nexusConfiguration.file, in a directory of its own that no daemon reads:
# no Nexus, Herdr server or Curriculum is given its path, and nothing
# watches it. It is sent once, by an operator, with the helper beside it
# (nexusConfiguration.bootstrap): it asks this place's versioned flow-meta
# for Configuration and goes on only on Unconfigured, sends the file's text
# as the one argument, requires Configured.Nexus, and reads Configuration
# back, requiring the request's Nexus values. Activation never runs it.
#
# Home imports this module only when it has a flow-0609 input
# (modules/home/default.nix), so without one nothing here is evaluated.
{
  config,
  inputs,
  lib,
  options,
  pkgs,
  ...
}:
let
  place = "v0609";
  version = "0.60.9";
  system = pkgs.stdenv.hostPlatform.system;
  flow = config.criomosHome.flow0609;
  selection = flow.nexusConfiguration;
  stateRoot = "${config.xdg.stateHome}/nexus/${place}";
  # The Flow place's State, its Store's directory (storeName), under the
  # place's state directory. A later Flow revision opens the same Store in
  # place. The Store at the state directory itself (flow.sema) is an older,
  # different one, never opened, moved or replayed from here.
  storeDirectory = "${stateRoot}/${flow.storeName}";
  # Where the request and its helper lie: read by no daemon.
  bootstrapDirectory = "${config.xdg.configHome}/nexus-${place}-bootstrap";
  beliefs = inputs.primary.inputs;
  curriculumSource = inputs.flow-0609.inputs.curriculum;
  # The Curriculum's sealed content: the roles its revision declares, and
  # each belief source Home's lock holds, copied whole with .git/HEAD
  # holding that source's locked revision, which is the form the
  # Curriculum reads a context root's revision in.
  curriculumContent = pkgs.runCommand "curriculum-content-${place}" { } (
    ''
      mkdir -p "$out"
      cp "${curriculumSource}/roles.datom" "$out/roles.datom"
    ''
    + lib.concatStrings (
      lib.mapAttrsToList
        (name: source: ''
          mkdir -p "$out/${name}"
          cp -R "${source}/." "$out/${name}/"
          mkdir "$out/${name}/.git"
          printf '%s\n' "${source.rev}" > "$out/${name}/.git/HEAD"
        '')
        {
          psyche = beliefs.psyche-belief;
          mind = beliefs.mind-belief;
          field = beliefs.field-belief;
        }
    )
  );
  absolute = lib.types.strMatching "/.+";
  # A path, or the empty string an unused Codex endpoint carries.
  pathOrEmpty = lib.types.strMatching "(/.+)?";

  # A Datom string as the Nexus writes it back: bare when it is one plain
  # token, in guillemets otherwise (the empty string too).
  plain = value: builtins.match "[A-Za-z0-9/._+-]+" value != null;
  datomString =
    value:
    if plain value then
      value
    else if lib.hasInfix "«" value || lib.hasInfix "»" value then
      throw "criomosHome.flow0609.nexusConfiguration: ${value} holds a guillemet."
    else
      "«${value}»";
  datomVector = items: if items == [ ] then "[]" else "[ ${lib.concatStringsSep " " items} ]";
  datomOption = value: if value == null then "None" else "Some.${datomString value}";
  endpointText =
    endpoint:
    "{ ${
      lib.concatStringsSep " " [
        (datomString endpoint.clientPath)
        (datomString endpoint.home)
        (datomString endpoint.controlSocketPath)
        (datomVector (map datomString endpoint.models))
      ]
    } }";
  profileText =
    profile:
    "{ ${
      lib.concatStringsSep " " [
        profile.kind
        (datomVector profile.sigils)
        (datomVector profile.interruptKeys)
        (datomVector profile.submitKeys)
      ]
    } }";
  # The runtime root is the user manager's %t, /run/user/<uid>: named at
  # activation, since a Lojix activation runs without XDG_RUNTIME_DIR.
  runtimeRootMark = "@runtimeRoot@";
  # Configure.Nexus's twelve fields, in order: the d7a8514 shape. The Meta
  # of the package that reads the 60000 receipt wait may take another; when
  # its exact field list is given, this text, the request it renders and the
  # bootstrap's read-back match below change with it, and nothing else.
  nexusText = lib.concatStringsSep " " [
    (datomString selection.sourceRoot)
    (endpointText selection.codexEndpoints.stable)
    (endpointText selection.codexEndpoints.next)
    (datomVector (map profileText selection.harnessProfiles))
    (datomVector selection.metaAspects)
    (datomOption selection.messageNexusPath)
    (datomOption selection.messageNexusBinary)
    "${runtimeRootMark}/${selection.curriculumNexusPath}"
    (toString selection.lease)
    (datomOption selection.presentationPrompt)
    (datomString selection.herdrSessionName)
    (datomString selection.herdrConfigRoot)
  ];
  requestTemplate = pkgs.writeText "configure-nexus-${place}.datom" "Configure.Nexus.{ ${nexusText} }\n";

  # The bootstrap, exactly, against this place with its versioned client.
  bootstrap = pkgs.writeShellApplication {
    name = "flow-nexus-bootstrap-${place}";
    text = ''
      meta=${flow.clients}/bin/flow-meta-${version}
      request=${lib.escapeShellArg selection.file}
      command=$(cat -- "$request")
      case $command in
        "Configure.Nexus.{ "*" }") ;;
        *) echo "flow-nexus-bootstrap-${place}: $request is not one Configure.Nexus request; nothing sent" >&2; exit 1 ;;
      esac
      nexus=''${command#"Configure.Nexus.{ "}
      nexus=''${nexus%" }"}

      before=$("$meta" Configuration)
      if [ "$before" != Unconfigured ]; then
        echo "flow-nexus-bootstrap-${place}: Configuration answered, not Unconfigured; nothing sent:" >&2
        printf '%s\n' "$before" >&2
        exit 1
      fi

      answer=$("$meta" "$(cat -- "$request")")
      case $answer in
        "Configured.Nexus."*) printf '%s\n' "$answer" ;;
        *) echo "flow-nexus-bootstrap-${place}: Configure.Nexus answered:" >&2; printf '%s\n' "$answer" >&2; exit 1 ;;
      esac

      after=$("$meta" Configuration)
      printf '%s\n' "$after"
      case $after in
        "Configuration.{ { $nexus }"*) ;;
        *) echo "flow-nexus-bootstrap-${place}: the Configuration read back does not hold the request's Nexus values" >&2; exit 1 ;;
      esac
    '';
  };

  codexEndpoint = lib.types.submodule {
    options = {
      clientPath = lib.mkOption {
        type = pathOrEmpty;
        description = "ClientPath: the Codex client Flow runs for this endpoint.";
      };
      home = lib.mkOption {
        type = pathOrEmpty;
        description = "Home: the endpoint's CODEX_HOME.";
      };
      controlSocketPath = lib.mkOption {
        type = pathOrEmpty;
        description = "ControlSocketPath: the endpoint's app-server control socket.";
      };
      models = lib.mkOption {
        type = lib.types.listOf (lib.types.strMatching "[A-Za-z0-9._-]+");
        description = "The models this endpoint serves; no model is on both endpoints.";
      };
    };
  };
  # The endpoint no model selects, as each running place carries one.
  unusedEndpoint = {
    clientPath = "";
    home = "";
    controlSocketPath = "";
    models = [ ];
  };
  harnessProfile = lib.types.submodule {
    options = {
      kind = lib.mkOption { type = lib.types.enum [ "Claude" "Codex" ]; };
      sigils = lib.mkOption { type = lib.types.listOf (lib.types.strMatching "[^ «»]+"); };
      interruptKeys = lib.mkOption { type = lib.types.listOf (lib.types.strMatching "[a-z]+"); };
      submitKeys = lib.mkOption { type = lib.types.listOf (lib.types.strMatching "[a-z]+"); };
    };
  };
  under = directory: path: lib.hasPrefix "${directory}/" path;
  # The patched Claude 2.1.333 (packages.claude-code-v0609, the paste
  # formatter patch), which the place's panes run before any other Claude.
  claudeV0609 = inputs.self.packages.${system}.claude-code-v0609;
  # The PATH the daemon and the shared app-server's tool commands run on:
  # v0609's place clients first, so a bare flow and flow-meta reach v0609,
  # then the pinned Herdr client, then the reviewed utility directories,
  # with no ~/.local/bin. It is the PATH they ran on under the isolated
  # roots, unchanged, so the app-server keeps its unit.
  toolPath = [
    "${flow.placeClients}/bin"
    "${config.criomosHome.herdrSessions.${selection.herdrSessionName}.package}/bin"
    "${config.home.profileDirectory}/bin"
    "/run/wrappers/bin"
    "/run/current-system/sw/bin"
  ];

  # The Herdr 0.8.2 (9eb5214) the NEXT place runs, patched to launch Codex
  # from an exact executable its configuration allows: the one package of
  # the session's server and of the Flow PATH (toolPath).
  herdr = inputs.herdr-0609.packages.${system}.herdr.overrideAttrs (previous: {
    patches = (previous.patches or [ ]) ++ [
      ../../../../patches/herdr/next-9eb5/codex-executable-selection.patch
    ];
  });
  # v0609's own Codex wrapper. Its CODEX_HOME is fixed to the one
  # authenticated home of the shared app-server (codex-next-candidate.nix),
  # and nothing is copied into it. Its PATH holds v0609's place clients
  # first, so a pane's flow and flow-meta reach v0609. It runs the Codex
  # that app-server runs.
  candidate = config.criomosHome.codexNextCandidate;
  codexWrapper = pkgs.writeShellApplication {
    name = "codex-${place}";
    text = ''
      export CODEX_HOME=${lib.escapeShellArg candidate.homeDirectory}
      export PATH=${flow.placeClients}/bin''${PATH:+:$PATH}
      exec ${candidate.package}/bin/codex "$@"
    '';
  };
  codexExecutable = "${codexWrapper}/bin/codex-${place}";
in
{
  imports = [
    ./isolated-roots.nix
    ./herdr-sessions.nix
    ./curriculum-instances.nix
    ./flow-0609-tracked-curriculum.nix
    (import ./flow-nexus-place.nix {
      inherit version;
      slug = "0609";
    })
  ];

  options.criomosHome.flow0609.storeName = lib.mkOption {
    type = lib.types.strMatching "[A-Za-z0-9._-]+";
    default = "store-a8481a11";
    description = "The directory of the place's Store under its state root: the Memory the place runs on, kept across Flow revisions, which open it in place. It was named by the first eight characters of the Flow revision that made it.";
  };

  options.criomosHome.flow0609.codexFlowClients = lib.mkOption {
    type = absolute;
    default = "${flow.placeClients}/bin";
    defaultText = lib.literalExpression "v0609's place clients";
    description = "The directory whose bare flow and flow-meta the shared Codex app-server's tool commands find first on PATH.";
  };

  options.criomosHome.flow0609.codexExecutable = lib.mkOption {
    type = absolute;
    readOnly = true;
    default = codexExecutable;
    description = "v0609's fixed-home Codex wrapper: the only executable its Herdr server accepts for a Codex launch, and so the ClientPath a v0609 Codex endpoint names.";
  };

  options.criomosHome.flow0609.nexusConfiguration = {
    sourceRoot = lib.mkOption {
      type = absolute;
      default = "${config.home.homeDirectory}/primary";
      description = "SourceRoot: the workspace, the primary checkout every place works in.";
    };
    codexEndpoints = {
      stable = lib.mkOption {
        type = codexEndpoint;
        default = unusedEndpoint;
        description = "The stable CodexEndpoint; by default unused, as the current place's is.";
      };
      next = lib.mkOption {
        type = codexEndpoint;
        default = unusedEndpoint;
        description = "The next CodexEndpoint: unused at v0609 (the stand-up runs Haiku only), with no models and no path, so it reaches no production app-server.";
      };
    };
    harnessProfiles = lib.mkOption {
      type = lib.types.listOf harnessProfile;
      default = [
        {
          kind = "Claude";
          sigils = [ "/" "!" "#" ];
          interruptKeys = [ "esc" "esc" ];
          submitKeys = [ "enter" ];
        }
        {
          kind = "Codex";
          sigils = [ "/" "!" ];
          interruptKeys = [ "esc" ];
          submitKeys = [ ];
        }
      ];
      description = "HarnessProfiles: each harness's command sigils, interrupt keys and submit keys.";
    };
    metaAspects = lib.mkOption {
      type = lib.types.listOf (lib.types.enum [ "Psyche" "Mind" "Field" ]);
      default = [ "Psyche" ];
      description = "MetaAspects.";
    };
    messageNexusPath = lib.mkOption {
      type = lib.types.nullOr absolute;
      default = null;
      description = "MessageNexusPath; null leaves the Message route unconfigured.";
    };
    messageNexusBinary = lib.mkOption {
      type = lib.types.nullOr absolute;
      default = null;
      description = "MessageNexusBinary; null leaves it unconfigured.";
    };
    curriculumNexusPath = lib.mkOption {
      type = lib.types.strMatching "[A-Za-z0-9._-][A-Za-z0-9/._-]*";
      default = config.criomosHome.curriculumInstances.${place}.socket;
      description = "CurriculumNexusPath: the dedicated Curriculum's socket, as a path under the user's runtime directory; written absolute.";
    };
    lease = lib.mkOption {
      type = lib.types.ints.positive;
      default = 60;
      description = "Lease: the pane lock's duration in seconds.";
    };
    presentationPrompt = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "PresentationPrompt; null configures none.";
    };
    herdrSessionName = lib.mkOption {
      type = lib.types.strMatching "[A-Za-z0-9._-]+";
      default = place;
      description = "HerdrSessionName: the dedicated Herdr server's named session.";
    };
    herdrConfigRoot = lib.mkOption {
      type = absolute;
      default = config.xdg.configHome;
      description = "HerdrConfigRoot: the user's configuration home, where the session's Herdr server, run in the user manager's environment, places its sockets; Flow sets it as XDG_CONFIG_HOME on its Herdr child commands only.";
    };
    file = lib.mkOption {
      type = absolute;
      readOnly = true;
      default = "${bootstrapDirectory}/configure-nexus.datom";
      description = "Where the complete Configure.Nexus request is written at activation, in a directory no daemon reads.";
    };
    bootstrap = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = bootstrap;
      description = "The helper that sends the request once, with this place's versioned flow-meta; linked beside the request, never run by activation.";
    };
  };

  config = {
    assertions = lib.mkIf flow.enable [
      {
        assertion = lib.all (model: !(builtins.elem model selection.codexEndpoints.next.models)) selection.codexEndpoints.stable.models;
        message = "criomosHome.flow0609.nexusConfiguration: a model is on both Codex endpoints; Flow refuses the request.";
      }
      {
        assertion = lib.all (
          endpoint: endpoint.models == [ ] || lib.all (path: path != "") [ endpoint.clientPath endpoint.home endpoint.controlSocketPath ]
        ) (lib.attrValues selection.codexEndpoints);
        message = "criomosHome.flow0609.nexusConfiguration: a Codex endpoint that serves a model names its client, home and socket.";
      }
      {
        assertion = !(lib.any (directory: under directory selection.file) [
          "${config.xdg.configHome}/nexus/${place}"
          stateRoot
          "${selection.herdrConfigRoot}/herdr"
        ]);
        message = "criomosHome.flow0609.nexusConfiguration.file lies where a daemon of ${place} reads.";
      }
    ];

    criomosHome.flow0609 = {
      inherit place;
      # The user manager's environment: HOME, XDG roots and runtime
      # directory as the user's own; its place file at
      # $XDG_CONFIG_HOME/nexus/v0609, and its Runtime and State as before.
      isolation = null;
      path = toolPath;
      # Its clients keep reading the place file where the isolated roots
      # held it, written with the same place at every activation, so their
      # store paths, the bare flow and flow-meta, and the shared
      # app-server's PATH stay as they are.
      clientPlaceFile = "${config.xdg.configHome}/nexus-${place}/nexus/${place}/flow-nexus.signal";
      stableHook = false;
      # The clients of the revision v0609 was first deployed at (flake.nix,
      # flow-0609-clients): byte-identical to the daemon revision's.
      clientRuntime = inputs.flow-0609-clients.packages.${system}.default;
      # A Store of its own, made empty by the ownedDirectories step before
      # the place file names it.
      stateDirectory = storeDirectory;
      # The native prompt-receipt wait, the production value for Claude and
      # Codex alike, beside the place file.
      nativePromptReceiptWaitMilliseconds = 60000;
      # Its own Curriculum and Herdr server, and nothing of the incumbent's.
      dependencies = [
        "${config.criomosHome.curriculumInstances.${place}.unit}.service"
        "${config.criomosHome.herdrSessions.${selection.herdrSessionName}.unit}.service"
      ];
      glibcAllocator = {
        arenaMaximum = 2;
        mmapThreshold = 1048576;
        trimThreshold = 131072;
      };
      memoryLimit = {
        maximum = "3G";
        swapMaximum = "0";
      };
    };

    # v0609 is a place of the user manager's environment: its runtime and
    # state directories are declared with the other places.
    criomosHome.nexusPlaces.places = lib.mkIf flow.enable (
      options.criomosHome.nexusPlaces.places.default ++ [ place ]
    );

    # The shared app-server's tool commands run on v0609's own PATH, the
    # roots' list above, with its first directory replaced by
    # codexFlowClients, whose bare flow and flow-meta its threads reach
    # (v0670's 0.72.0 clients, flow-0670.nix, dp6u); then the same Herdr,
    # then the reviewed utility directories, with no ~/.local/bin and no
    # NEXT directory. Its home, listener and Codex stay as they are.
    criomosHome.codexNextCandidate.path = lib.mkIf flow.enable (
      [ config.criomosHome.flow0609.codexFlowClients ] ++ lib.tail toolPath
    );

    # The app-server uses the auth.json already in its home, and its start
    # copies none in: it starts only when that home and its auth.json are
    # ready, and otherwise fails closed.
    criomosHome.codexNextCandidate.authReadiness = lib.mkIf flow.enable "require";

    # v0609's place clients, by their bare names, as the bare flow and
    # flow-meta (~/.local/bin, flow-current.nix); flow-0670.nix forces them
    # to v0670's matched clients (zdt7).
    criomosHome.flowCurrent = lib.mkIf flow.enable {
      directory = "${flow.placeClients}/bin";
      flow = "flow";
      flowMeta = "flow-meta";
    };

    # The Store's directory, after its parent, the roots' state root
    # (parent-first), so it stands before the place file names it and before
    # any unit starts.
    criomosHome.ownedDirectories.absolute = lib.mkIf flow.enable [ storeDirectory ];

    # The patched Herdr 0.8.2 (9eb5214), in the user manager's environment:
    # its sockets under the user's configuration home, and its panes on the
    # user's own PATH with the patched Claude first. The Flow Nexus, the
    # shared app-server and every other profile keep the stock claude-code.
    criomosHome.herdrSessions = lib.mkIf flow.enable {
      ${selection.herdrSessionName} = {
        package = herdr;
        pathPrefix = [ "${claudeV0609}/bin" ];
        # Its server runs outside the user manager, started by hand: a unit
        # here would be started by every Home activation (it is wanted by
        # default.target) and by flow-nexus-0609's Wants, against that server.
        userManagerUnit = false;
      };
    };

    # The Curriculum this Flow's flake pins, on its sealed content: the belief
    # sources Home's lock holds, with nothing to refresh, and the roles that
    # Curriculum revision declares. It reads the flow records in the workspace.
    criomosHome.curriculumInstances = lib.mkIf flow.enable {
      ${place} = {
        package = inputs.flow-0609.packages.${system}.curriculum;
        runtimeHome = "nexus/${place}/curriculum-runtime";
        psychesRepository = "${curriculumContent}/psyche";
        mindContext = "${curriculumContent}/mind";
        fieldContext = "${curriculumContent}/field";
        refreshProgram = "${pkgs.coreutils}/bin/true";
        rolesFile = "${curriculumContent}/roles.datom";
        recordsDirectory = "${config.home.homeDirectory}/primary/flows";
      };
    };

    # The complete request, written at every activation; the runtime root is
    # the user manager's %t, named by the uid since a Lojix activation runs
    # without XDG_RUNTIME_DIR. Its helper lies beside it.
    home.activation.flowNexusRequest0609 = lib.mkIf flow.enable (
      lib.hm.dag.entryBetween [ "reloadSystemd" ] [ "writeBoundary" ] ''
        runtimeRoot="/run/user/$(id -u)"
        request="$(mktemp)"
        ${pkgs.gnused}/bin/sed "s|${runtimeRootMark}|$runtimeRoot|g" ${requestTemplate} > "$request"
        run ${pkgs.coreutils}/bin/install -D -m 0600 "$request" ${lib.escapeShellArg selection.file}
        rm -f "$request"
      ''
    );
    # The shared Herdr configuration accepts v0609's Codex wrapper beside the
    # Flow clients it already holds; the session's server reads it at start.
    criomosHome.herdr.extraCodexExecutables = lib.mkIf flow.enable [ codexExecutable ];

    home.file = lib.mkIf flow.enable {
      "${lib.removePrefix "${config.home.homeDirectory}/" bootstrapDirectory}/flow-nexus-bootstrap-${place}".source =
        "${bootstrap}/bin/flow-nexus-bootstrap-${place}";
    };
  };
}
