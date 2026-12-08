# Flow 0.67.0 at a place of its own, v0670, beside every running version
# and touching none of it (onbn, o2yp, 7hyg): a fresh Store, its own sockets,
# its own Curriculum and its own Herdr session with a configuration root of
# its own.
#
# The daemon runs under its own isolated roots: XDG_CONFIG_HOME, state and
# runtime roots of its own and a PATH of its own, with the user's HOME passed
# through, so the native session a moved Claude thread keeps under
# ~/.claude is the one it resumes. Its place is not one of the shared
# places, so the shared tmpfiles file is unchanged. Its Runtime is
# /run/user/<uid>/nexus/v0670 (flow.sock, flow-meta.sock), its State
# ~/.local/state/nexus/v0670 (flow.sema).
#
# Its Herdr server, session v0670, runs in the user manager's environment,
# so its panes have the user's HOME, runtime directory, graphical session
# and agents, with only XDG_CONFIG_HOME replaced by the session's own root
# (herdrConfigRoot), where its sockets lie. Its panes put ~/.local/bin first
# on PATH, so a bare flow and flow-meta in them are the one wrapper pair.
#
# Its routing to the incumbent: flow-incumbent.datom in the Runtime names the
# incumbent's ordinary socket and a handshake timeout. The 0.67.0 clients
# check v0670 first and fall back to the incumbent before writing a request;
# the daemon reads the file when it opens, and refuses to start on a
# malformed one. It is written at every activation, before units are
# reloaded, since the Runtime is emptied at reboot; a tmpfiles rule writes
# it again at every start of the user manager.
#
# Its Memory starts unconfigured. Home renders Configure.Nexus, whole, to a
# file no daemon reads, with a helper that sends it once;
# the owner's other definitions are replayed by hand through v0670's
# flow-meta. The bare flow and flow-meta in ~/.local/bin are v0670's
# clients matched to its daemon, flow-0.72.0 and flow-meta-0.72.0 (zdt7).
#
# The flow-only MCP configuration (mfc9): one stdio server, flow-mcp 0.2.3
# on v0670's ordinary socket, and no flow-meta-mcp. It is the configuration
# Book Haiku proved MCP-only send, receive and answer with at v0670 (eulw),
# written at every activation to flowOnlyMcpFile, since its socket path
# holds the uid, which no declaration holds. Book's v0670 harness flags name
# that file with --mcp-config, so a launch or refresh Flow makes keeps the
# tool; no other seat and no wrapper names it. The servers inherit the
# thread's FLOW_ID, which Flow exports to the pane.
#
# Its daemon is exact Flow 0.72.0 in place (a87v, rdqb): the sealed envelope
# flow-0720 runs at v0670's place, on its Store, sockets, Herdr and
# Curriculum, while every client, the hook and the place clients stay 0.67.0's
# (clientRuntime), so no pane, PATH or Herdr server changes. Admin callers
# reach it with its matched clients, flow-0.72.0 and flow-meta-0.72.0 (udcg);
# 0.67.0's meta client, which speaks meta 0.110, is refused by it.
#
# Home imports this module only when it has a flow-0670 input
# (modules/home/default.nix).
{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  place = "v0670";
  version = "0.67.0";
  daemonVersion = "0.72.0";
  system = pkgs.stdenv.hostPlatform.system;
  flow = config.criomosHome.flow0670;
  selection = flow.nexusConfiguration;
  home = config.home.homeDirectory;
  stateRoot = "${config.xdg.stateHome}/nexus/${place}";
  configRoot = "${config.xdg.configHome}/nexus-${place}";
  runtimeHome = "nexus/${place}";
  # Where the request and its helper lie: read by no daemon.
  bootstrapDirectory = "${config.xdg.configHome}/nexus-${place}-bootstrap";
  # v0670's Curriculum (dig7, mc2c): the revision whose contract Flow 0.67.0
  # speaks, built on its own build base. Roles stay with that source; the
  # three context checkouts have no writer besides the Nexus's refresh hook.
  curriculumSource = inputs.curriculum-0670;
  curriculumContext = curriculumSource.inputs.base.lib.contexts.${system};
  curriculumPackage =
    (import "${curriculumSource}/Cargo.nix" {
      inherit (curriculumContext) pkgs buildRustCrateForPkgs;
      defaultCrateOverrides = curriculumContext.crateOverrides;
      rootFeatures = [
        "default"
        "datom"
      ];
    }).rootCrate.build;
  curriculumCheckouts =
    lib.mapAttrs
      (name: origin: {
        directory = "${stateRoot}/curriculum-context/${name}";
        inherit origin;
        branch = "main";
      })
      {
        psyche = "https://github.com/LiGoldragon/psyche-belief.git";
        mind = "https://github.com/LiGoldragon/mind-belief.git";
        field = "https://github.com/LiGoldragon/field-belief.git";
      };
  curriculumRefresh = import ./flow-0670-curriculum-refresh.nix {
    inherit lib pkgs;
    checkouts = curriculumCheckouts;
  };
  absolute = lib.types.strMatching "/.+";
  pathOrEmpty = lib.types.strMatching "(/.+)?";

  # A Datom string as the Nexus writes it back: bare when it is one plain
  # token, in guillemets otherwise (the empty string too).
  plain = value: builtins.match "[A-Za-z0-9/._+-]+" value != null;
  datomString =
    value:
    if plain value then
      value
    else if lib.hasInfix "«" value || lib.hasInfix "»" value then
      throw "criomosHome.flow0670.nexusConfiguration: ${value} holds a guillemet."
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
  # Configure.Nexus's twelve fields, in order: the shape 0.67.0 reads
  # (meta-signal-flow d3f49354, unchanged from 0.60.9's).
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
      clientPath = lib.mkOption { type = pathOrEmpty; };
      home = lib.mkOption { type = pathOrEmpty; };
      controlSocketPath = lib.mkOption { type = pathOrEmpty; };
      models = lib.mkOption { type = lib.types.listOf (lib.types.strMatching "[A-Za-z0-9._-]+"); };
    };
  };
  # The endpoint no model selects, including both when Codex is disabled.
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

  # The Herdr 0.8.2 (9eb5214), patched to launch Codex from an exact executable
  # its configuration allows: one package for the session's server and the
  # daemon's PATH. The input keeps its herdr-0609 name (flake.nix).
  herdr = inputs.herdr-0609.packages.${system}.herdr.overrideAttrs (previous: {
    patches = (previous.patches or [ ]) ++ [
      ../../../../patches/herdr/next-9eb5/codex-executable-selection.patch
    ];
  });
  herdrSession = config.criomosHome.herdrSessions.${selection.herdrSessionName};

  # The incumbent's ordinary socket and the handshake timeout, as the
  # Runtime's flow-incumbent.datom holds them.
  incumbentFile = "${runtimeRootMark}/${runtimeHome}/flow-incumbent.datom";
  incumbentText = "{ ${runtimeRootMark}/${flow.incumbent.socket} ${toString flow.incumbent.handshakeMilliseconds} }";

  # The flow-only MCP configuration, as Claude reads it with --mcp-config:
  # Book's proven file, byte for byte, once the runtime root is named.
  flowMcp = inputs.flow-0720.packages.${system}.flow-mcp;
  flowOnlyMcpFile = "${config.xdg.configHome}/flow-mcp-${place}/flow-only.json";
  # The clients matched to the daemon, under their versioned names, reaching
  # v0670 through its place configuration.
  matchedCli =
    name: raw:
    pkgs.writeShellScript name ''
      XDG_CONFIG_HOME=${flow.placeConfiguration} exec ${flow.package}/bin/${raw} "$*"
    '';
  matchedClients = pkgs.runCommand "flow-${place}-matched-clients-${daemonVersion}" { } ''
    mkdir -p $out/bin
    ln -s ${matchedCli "flow-${daemonVersion}" "flow"} $out/bin/flow-${daemonVersion}
    ln -s ${matchedCli "flow-meta-${daemonVersion}" "flow-meta"} $out/bin/flow-meta-${daemonVersion}
  '';
  # The same matched clients under the bare names: the current clients,
  # flowCurrent (flow-current.nix).
  bareMatchedClients = pkgs.runCommand "flow-${place}-bare-matched-clients-${daemonVersion}" { } ''
    mkdir -p $out/bin
    ln -s ${matchedCli "flow-${daemonVersion}" "flow"} $out/bin/flow
    ln -s ${matchedCli "flow-meta-${daemonVersion}" "flow-meta"} $out/bin/flow-meta
  '';
  flowOnlyMcpTemplate = pkgs.writeText "flow-only-mcp-${place}.json" (
    builtins.toJSON {
      mcpServers.flow = {
        type = "stdio";
        command = "${flowMcp}/bin/flow-mcp";
        args = [ "${runtimeRootMark}/${runtimeHome}/flow.sock" ];
      };
    }
    + "\n"
  );
in
{
  imports = [
    ./isolated-roots.nix
    ./herdr-sessions.nix
    ./curriculum-instances.nix
    ./flow-0670-codex.nix
    (import ./flow-nexus-place.nix {
      inherit version;
      slug = "0670";
    })
  ];

  options.criomosHome.flow0670.incumbent = {
    socket = lib.mkOption {
      type = lib.types.strMatching "[A-Za-z0-9._-][A-Za-z0-9/._-]*";
      # Kept as it was, so v0670's incumbent file, its tmpfiles rule and its
      # activation text stay byte-identical; the v0609 place is retired.
      default = "nexus/v0609/flow.sock";
      description = "The incumbent's ordinary socket, as a path under the user's runtime directory: the place 0.67.0's clients fall back to and its daemon bridges Notices to.";
    };
    handshakeMilliseconds = lib.mkOption {
      type = lib.types.ints.positive;
      default = 2000;
      description = "The handshake timeout in milliseconds for a call to the incumbent.";
    };
  };

  options.criomosHome.flow0670.flowOnlyMcpFile = lib.mkOption {
    type = absolute;
    readOnly = true;
    default = flowOnlyMcpFile;
    description = "The flow-only MCP configuration of v0670's Claude threads, the path a seat's harness flags name with --mcp-config: flow-mcp on v0670's ordinary socket, no flow-meta-mcp.";
  };

  options.criomosHome.flow0670.nexusConfiguration = {
    sourceRoot = lib.mkOption {
      type = absolute;
      default = "${home}/primary";
      description = "SourceRoot: the workspace every place works in.";
    };
    codexEndpoints = {
      stable = lib.mkOption {
        type = codexEndpoint;
        default = unusedEndpoint;
      };
      next = lib.mkOption {
        type = codexEndpoint;
        default = unusedEndpoint;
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
    };
    metaAspects = lib.mkOption {
      type = lib.types.listOf (lib.types.enum [ "Psyche" "Mind" "Field" ]);
      default = [ "Psyche" ];
    };
    messageNexusPath = lib.mkOption {
      type = lib.types.nullOr absolute;
      default = null;
    };
    messageNexusBinary = lib.mkOption {
      type = lib.types.nullOr absolute;
      default = null;
    };
    curriculumNexusPath = lib.mkOption {
      type = lib.types.strMatching "[A-Za-z0-9._-][A-Za-z0-9/._-]*";
      default = config.criomosHome.curriculumInstances.${place}.socket;
      description = "CurriculumNexusPath, as a path under the user's runtime directory; written absolute.";
    };
    lease = lib.mkOption {
      type = lib.types.ints.positive;
      default = 60;
    };
    presentationPrompt = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
    };
    herdrSessionName = lib.mkOption {
      type = lib.types.strMatching "[A-Za-z0-9._-]+";
      default = place;
      description = "HerdrSessionName: the session of v0670's own Herdr server.";
    };
    herdrConfigRoot = lib.mkOption {
      type = absolute;
      default = "${config.xdg.configHome}/herdr-${place}";
      description = "HerdrConfigRoot: the session's own configuration root, where its sockets lie, apart from the user's configuration home and every other session's.";
    };
    herdrClientDefault = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = import ../../../../lib/herdr-client-default.nix {
        inherit pkgs;
        executable = "${herdr}/bin/herdr";
        configRoot = selection.herdrConfigRoot;
        sessionName = selection.herdrSessionName;
      };
      description = "Immutable bare Herdr client for this place, installable independently of Home activation.";
    };
    file = lib.mkOption {
      type = absolute;
      readOnly = true;
      default = "${bootstrapDirectory}/configure-nexus.datom";
    };
    bootstrap = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = bootstrap;
    };
  };

  config = {
    assertions = lib.mkIf flow.enable [
      {
        assertion = !(lib.any (directory: under directory selection.file) [
          configRoot
          stateRoot
          selection.herdrConfigRoot
        ]);
        message = "criomosHome.flow0670.nexusConfiguration.file lies where a daemon of ${place} reads.";
      }
      {
        assertion = selection.herdrConfigRoot != config.xdg.configHome;
        message = "criomosHome.flow0670.nexusConfiguration.herdrConfigRoot is the user's configuration home; v0670's Herdr root is its own.";
      }
    ];

    criomosHome.flow0670 = {
      inherit place daemonVersion;
      # v0670 still supplies the inherited clients, Herdr and Curriculum.
      # A daemon must not be able to take the forwarded ordinary socket back.
      runDaemon = false;
      # The daemon from exact 0.72.0; the clients, hook and place clients
      # from 0.67.0's own build.
      source = "flow-0720";
      clientRuntime = inputs.flow-0670.packages.${system}.default;
      # v0670's own Codex app-server (wfe0, lsp9): it stays stopped until the
      # living's device login writes ~/.codex-v0670/auth.json.
      codex.enable = true;
      isolation = place;
      # Keep-old: an activation never restarts the daemon; a change lands at
      # its next start (022q).
      keepOld = true;
      # Its own flow-hook, the sibling of its daemon: no bare link.
      stableHook = false;
      nativePromptReceiptWaitMilliseconds = 60000;
      dependencies = [
        "${config.criomosHome.curriculumInstances.${place}.unit}.service"
        "${herdrSession.unit}.service"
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

    # The daemon's roots: the user's HOME passed through, its own
    # configuration, state and runtime roots, and a PATH holding its own
    # clients, the Herdr it drives, then the user's profile (flow-id, which
    # Adopt runs) and the system's. The place clients stay here: this PATH
    # is also baked into the Codex wrapper whose store path Flow's memory
    # names as ClientPath, so changing it changes that path (022q).
    criomosHome.isolatedRoots = lib.mkIf flow.enable {
      ${place} = {
        home = null;
        configHome = configRoot;
        stateHome = stateRoot;
        inherit runtimeHome;
        path = [
          "${flow.placeClients}/bin"
          "${herdr}/bin"
          "${config.home.profileDirectory}/bin"
          "/run/wrappers/bin"
          "/run/current-system/sw/bin"
        ];
      };
    };

    # Its Herdr server in the user manager's environment, at its own root;
    # its panes reach the bare flow and flow-meta in ~/.local/bin, first on
    # their PATH (flow-current.nix). Keep-old: an activation never ends the
    # panes; a change lands at the server's next start (022q).
    criomosHome.herdrSessions = lib.mkIf flow.enable {
      ${selection.herdrSessionName} = {
        package = herdr;
        configRoot = selection.herdrConfigRoot;
        pathPrefix = [ "${home}/.local/bin" ];
        keepOld = true;
      };
    };

    criomosHome.curriculumInstances = lib.mkIf flow.enable {
      ${place} = {
        package = curriculumPackage;
        runtimeHome = "${runtimeHome}/curriculum-runtime";
        psychesRepository = curriculumCheckouts.psyche.directory;
        mindContext = curriculumCheckouts.mind.directory;
        fieldContext = curriculumCheckouts.field.directory;
        refreshProgram = "${curriculumRefresh}";
        rolesFile = "${curriculumSource}/roles.datom";
        recordsDirectory = "${home}/primary/flows";
      };
    };

    # The request and the incumbent file, written at every activation, before
    # units are reloaded; the incumbent file after the owned directories are
    # made, since it lies in the Runtime.
    home.activation.flowNexusRequest0670 = lib.mkIf (flow.enable && flow.runDaemon) (
      lib.hm.dag.entryBetween [ "reloadSystemd" ] [ "writeBoundary" config.criomosHome.ownedDirectories.step ] ''
        runtimeRoot="/run/user/$(id -u)"
        request="$(mktemp)"
        ${pkgs.gnused}/bin/sed "s|${runtimeRootMark}|$runtimeRoot|g" ${requestTemplate} > "$request"
        run ${pkgs.coreutils}/bin/install -D -m 0600 "$request" ${lib.escapeShellArg selection.file}
        rm -f "$request"
        incumbent="$(mktemp)"
        printf '%s\n' "${incumbentText}" | ${pkgs.gnused}/bin/sed "s|${runtimeRootMark}|$runtimeRoot|g" > "$incumbent"
        run ${pkgs.coreutils}/bin/install -m 0600 "$incumbent" "${lib.replaceStrings [ runtimeRootMark ] [ "$runtimeRoot" ] incumbentFile}"
        rm -f "$incumbent"
      ''
    );

    # The flow-only MCP configuration, written at every activation with the
    # runtime root named; it lies outside the Runtime, so it outlives a
    # reboot, and is read only when a Claude starts.
    home.activation.flowOnlyMcp0670 = lib.mkIf flow.enable (
      lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        runtimeRoot="/run/user/$(id -u)"
        mcp="$(mktemp)"
        ${pkgs.gnused}/bin/sed "s|${runtimeRootMark}|$runtimeRoot|g" ${flowOnlyMcpTemplate} > "$mcp"
        run ${pkgs.coreutils}/bin/install -D -m 0600 "$mcp" ${lib.escapeShellArg flowOnlyMcpFile}
        rm -f "$mcp"
      ''
    );

    # At every start of the user manager, after the Runtime is made.
    xdg.configFile = lib.mkIf flow.enable (
      lib.optionalAttrs (!flow.runDaemon) {
        "systemd/user/${flow.unit}.service".source = config.lib.file.mkOutOfStoreSymlink "/dev/null";
      }
      // lib.optionalAttrs flow.runDaemon {
        "user-tmpfiles.d/flow-${place}-incumbent.conf".text =
          "f+ %t/${runtimeHome}/flow-incumbent.datom 0600 - - - { %t/${flow.incumbent.socket} ${toString flow.incumbent.handshakeMilliseconds} }\n";
      }
    );

    home.packages = lib.mkIf flow.enable [ matchedClients ];

    home.file = lib.mkIf (flow.enable && flow.runDaemon) {
      "${lib.removePrefix "${home}/" bootstrapDirectory}/flow-nexus-bootstrap-${place}".source =
        "${bootstrap}/bin/flow-nexus-bootstrap-${place}";
    };

    # Every Codex app-server's tool commands, the Flow seat's, which v0670's
    # Codex seats run on, included, run on this PATH: ~/.local/bin, the one
    # stable place of the bare flow and flow-meta (flow-current.nix), so a
    # version change reaches its threads with no restart; then the same
    # Herdr, then the reviewed utility directories, with no NEXT directory.
    # The app-server uses the auth.json already in its home, and its start
    # copies none in: it starts only when that home and its auth.json are
    # ready, and otherwise fails closed. These two settings were made by the
    # retired v0609 place and are kept unchanged.
    criomosHome.codexAppServers.path = lib.mkIf flow.enable [
      "${home}/.local/bin"
      "${herdr}/bin"
      "${config.home.profileDirectory}/bin"
      "/run/wrappers/bin"
      "/run/current-system/sw/bin"
    ];
    criomosHome.codexAppServers.authReadiness = lib.mkIf flow.enable "require";

    # The bare flow and flow-meta, wherever they are made from flowCurrent
    # (flow-current.nix: ~/.local/bin and the shared Codex app-server's
    # PATH), fall back to the clients matched to v0670's daemon until a
    # stable place explicitly declares its clients.
    criomosHome.flowCurrent = lib.mkIf flow.enable {
      directory = lib.mkDefault "${bareMatchedClients}/bin";
      flow = lib.mkDefault "flow";
      flowMeta = lib.mkDefault "flow-meta";
    };
  };
}
