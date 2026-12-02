# One Flow version, beside every other, as its own unit (flow-versions.nix
# lists them): the unit flow-nexus-<version> and the CLIs flow-<version> and
# flow-meta-<version>, at a place of its own with its own sockets and Store.
# It runs in the user manager's environment: the user's HOME and XDG roots,
# its place file at $XDG_CONFIG_HOME/nexus/<place>, its Runtime and State
# declared with the other places, and a PATH of its own (toolPath). It
# drives its own Herdr server, session <place>, also in the user manager's
# environment, and composes through its own Curriculum, the one its flake
# pins. It reaches no unit, socket, directory or link of another version,
# and falls back to none. The bare names are wrappers (flow-versions.nix).
#
# `slug` names the version's options (criomosHome.flow<slug>) and its
# derivations; `place` names its sockets' and Store's directories and its
# Herdr session and Curriculum. A version first deployed under another name
# keeps its slug and place, so the store paths of what it runs, and the Herdr
# session its panes live in, stay as they are.
#
# Its Memory starts unconfigured. Home renders its one initial request,
# Configure.Nexus, whole, from the options of nexusConfiguration: SourceRoot,
# the stable and next Codex endpoints, the harness profiles, the meta
# aspects, the Message path and binary, CurriculumNexusPath (this
# Curriculum's socket), Lease, the presentation prompt, HerdrSessionName
# (the place) and HerdrConfigRoot (the user's configuration home, where the
# session's server places its sockets). A Memory configured earlier with
# another root is given this one by the same request, sent again whole. Flow
# sets XDG_CONFIG_HOME from HerdrConfigRoot on its Herdr child commands only;
# the daemon's own environment names no Herdr root, so the session is found
# from the request or not at all.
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
# The shared Codex app-server runs on one version's PATH and accepts one
# version's Codex wrapper (sharedAppServer); every other version's Codex
# endpoints stay unused.
{
  version,
  slug,
  place,
  input,
  clientsInput ? input,
  storeName ? "store",
  sharedAppServer ? false,
  isolatedClientPlaceFile ? false,
  # The flake input of flow-mcp, whose servers run beside each thread of
  # this place (flow-mcp-place.nix); null gives the place none. Only a Flow
  # that serves the paired FromFlowId entrances (0.61.0 and later) takes it.
  flowMcpInput ? null,
}:
{
  config,
  inputs,
  lib,
  options,
  pkgs,
  ...
}:
let
  system = pkgs.stdenv.hostPlatform.system;
  flow = config.criomosHome.${optionName};
  optionName = "flow${slug}";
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
  curriculumSource = inputs.${input}.inputs.curriculum;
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
      throw "criomosHome.${optionName}.nexusConfiguration: ${value} holds a guillemet."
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
  # this version's place clients first, so a bare flow and flow-meta reach it,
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
  # This version's own Codex wrapper. Its CODEX_HOME is fixed to the one
  # authenticated home of the shared app-server (codex-next-candidate.nix),
  # and nothing is copied into it. Its PATH holds this version's place clients
  # first, so a pane's flow and flow-meta reach it. It runs the Codex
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
    (import ./flow-nexus-place.nix {
      inherit version slug input;
      unitName = "flow-nexus-${version}";
    })
  ]
  ++ lib.optional (flowMcpInput != null) (
    import ./flow-mcp-place.nix {
      inherit place;
      input = flowMcpInput;
      claude = claudeV0609;
    }
  );

  options.criomosHome.${optionName} = {
    storeName = lib.mkOption {
      type = lib.types.strMatching "[A-Za-z0-9._-]+";
      default = storeName;
      description = "The directory of the place's Store under its state root: the Memory the place runs on, kept across Flow revisions, which open it in place.";
    };

    codexExecutable = lib.mkOption {
      type = absolute;
      readOnly = true;
      default = codexExecutable;
      description = "This version's fixed-home Codex wrapper: the only executable its Herdr server accepts for a Codex launch, and so the ClientPath its Codex endpoint names.";
    };

    nexusConfiguration = {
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
          description = "The next CodexEndpoint: by default unused, with no models and no path, so it reaches no production app-server.";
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
  };

  config = {
    assertions = lib.mkIf flow.enable [
      {
        assertion = lib.all (model: !(builtins.elem model selection.codexEndpoints.next.models)) selection.codexEndpoints.stable.models;
        message = "criomosHome.${optionName}.nexusConfiguration: a model is on both Codex endpoints; Flow refuses the request.";
      }
      {
        assertion = lib.all (
          endpoint: endpoint.models == [ ] || lib.all (path: path != "") [ endpoint.clientPath endpoint.home endpoint.controlSocketPath ]
        ) (lib.attrValues selection.codexEndpoints);
        message = "criomosHome.${optionName}.nexusConfiguration: a Codex endpoint that serves a model names its client, home and socket.";
      }
      {
        assertion = !(lib.any (directory: under directory selection.file) [
          "${config.xdg.configHome}/nexus/${place}"
          stateRoot
          "${selection.herdrConfigRoot}/herdr"
        ]);
        message = "criomosHome.${optionName}.nexusConfiguration.file lies where a daemon of ${place} reads.";
      }
    ];

    criomosHome.${optionName} = {
      inherit place;
      # The user manager's environment: HOME, XDG roots and runtime
      # directory as the user's own; its place file at
      # $XDG_CONFIG_HOME/nexus/<place>, and its Runtime and State.
      isolation = null;
      path = toolPath;
      # A version first run under isolated roots keeps its clients reading
      # the place file where those roots held it, written with the same
      # place at every activation, so their store paths, the wrappers
      # reaching them, and the shared app-server's PATH stay as they are.
      clientPlaceFile = lib.mkIf isolatedClientPlaceFile "${config.xdg.configHome}/nexus-${place}/nexus/${place}/flow-nexus.signal";
      stableHook = false;
      # The clients of clientsInput: by default the daemon's own; a version
      # may keep the clients of the revision it was first deployed at, when
      # they are byte-identical to the daemon revision's.
      clientRuntime = inputs.${clientsInput}.packages.${system}.default;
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

    # The place is one of the user manager's environment: its runtime and
    # state directories are declared with the other places.
    criomosHome.nexusPlaces.places = lib.mkIf flow.enable (
      options.criomosHome.nexusPlaces.places.default ++ [ place ]
    );

    # The version holding the shared app-server (sharedAppServer) runs its
    # tool commands on its own PATH, the list above: its place clients
    # first, so a bare flow and flow-meta in its threads reach it, then the
    # same Herdr, then the reviewed utility directories, with no
    # ~/.local/bin. Its home, listener and Codex stay as they are.
    criomosHome.codexNextCandidate.path = lib.mkIf (flow.enable && sharedAppServer) toolPath;

    # The app-server uses the auth.json already in its home, and its start
    # copies none in: it starts only when that home and its auth.json are
    # ready, and otherwise fails closed.
    criomosHome.codexNextCandidate.authReadiness = lib.mkIf (flow.enable && sharedAppServer) "require";

    # The version's CLIs, for the wrappers (flow-versions.nix).
    criomosHome.flowVersions.${version} = lib.mkIf flow.enable {
      inherit (flow) clients unit;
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
        pathPrefix =
          lib.optional (flowMcpInput != null) config.criomosHome.flowMcp.${place}.claudePath
          ++ [ "${claudeV0609}/bin" ];
      };
    };

    # The Curriculum this Flow's flake pins, on its sealed content: the belief
    # sources Home's lock holds, with nothing to refresh, and the roles that
    # Curriculum revision declares. It reads the flow records in the workspace.
    criomosHome.curriculumInstances = lib.mkIf flow.enable {
      ${place} = {
        package = inputs.${input}.packages.${system}.curriculum;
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
    home.activation.${"flowNexusRequest${slug}"} = lib.mkIf flow.enable (
      lib.hm.dag.entryBetween [ "reloadSystemd" ] [ "writeBoundary" ] ''
        runtimeRoot="/run/user/$(id -u)"
        request="$(mktemp)"
        ${pkgs.gnused}/bin/sed "s|${runtimeRootMark}|$runtimeRoot|g" ${requestTemplate} > "$request"
        run ${pkgs.coreutils}/bin/install -D -m 0600 "$request" ${lib.escapeShellArg selection.file}
        rm -f "$request"
      ''
    );
    # The shared Herdr configuration accepts the app-server version's Codex
    # wrapper beside the Flow clients it already holds; a session's server
    # reads it at start.
    criomosHome.herdr.extraCodexExecutables = lib.mkIf (flow.enable && sharedAppServer) [ codexExecutable ];

    home.file = lib.mkIf flow.enable {
      "${lib.removePrefix "${config.home.homeDirectory}/" bootstrapDirectory}/flow-nexus-bootstrap-${place}".source =
        "${bootstrap}/bin/flow-nexus-bootstrap-${place}";
    };
  };
}
