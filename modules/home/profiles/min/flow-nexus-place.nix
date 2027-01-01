# A Flow Nexus unit that starts in its place (vision:nexus-v1, "A Nexus starts
# in its place"): `slug` is the version without its dots (0533), `version`
# the dotted one (0.53.3). It is started with the place's name, `main` or
# `next`, and reads nothing at start but its Place, from its place file,
# $XDG_CONFIG_HOME/nexus/<place>/flow-nexus.signal: the place's Runtime
# (flow.sock, flow-meta.sock) and State (flow.sema). The file is written at
# every activation, with translator's nexus-configure, for it holds the user's
# runtime directory, /run/user/<uid>/nexus/<place>, which no declaration holds;
# a Nexus with no place file refuses to start, naming it, so Home always
# writes it. The unit selects the Place and may supply configured allocator
# settings; policy remains in the Nexus Memory.
#
# Two places are two names: the stable version runs at `main`, a candidate
# at `next` with its own memory. A version becomes main by being started at
# `main`, the previous version at main having stopped; it opens main's
# memory and upgrades it in place. Every flow-facing path names the place,
# never a version: the hook settings of every Claude flow name
# $XDG_RUNTIME_DIR/nexus/main/flow.sock, the socket whichever version is
# main serves.
#
# The place's two directories are shared with every other Nexus at it and
# declared once by nexus-places.nix; the unit names no RuntimeDirectory or
# StateDirectory, is ordered after the unit that makes them, and asserts its
# place is declared.
#
# The Nexus announces readiness (READY=1 once both sockets are bound).
# Its executable opens its committed Memory configuration. The meta socket
# owns policy changes; Home provides the unit, binaries, clients and Place.
# Versioned clients share placeConfiguration, which selects that Place.
#
# The hook command it writes into every Claude flow is
# ~/.local/bin/flow-hook when this version holds the stable hook
# (stableHook): Home points that path at this version's flow-hook. Memory
# holds HarnessHook policy; the next version repoints the executable link.
#
# A version may instead run isolated (isolation): under a named set of its
# own roots (isolated-roots.nix), alone, at a place of its own that no other
# Nexus shares. Its place file lies under that set's configuration home, its
# Runtime and State are the set's runtime and state roots, and the daemon
# runs under env -i with that set's environment, so it inherits no root,
# socket override or PATH entry of the user manager. It holds no bare link,
# and the units it wants (dependencies) are its own Herdr server and
# Curriculum. Its hook is its own flow-hook (hook): the sibling of its
# daemon while its Memory names none.
#
# A version may give its place a State of its own (stateDirectory), a fresh
# Store apart from its roots' state root, and a native prompt-receipt wait
# (nativePromptReceiptWaitMilliseconds), written beside its place file by the
# same activation step. Left at their defaults, nothing rendered changes.
#
# A version may run a daemon from another Flow input (source, with its
# daemonVersion) while its clients, hook and place clients stay the earlier
# build's (clientRuntime): a daemon-only upgrade in place, which leaves every
# PATH, pane and Herdr server that names the clients as it is.
{ version, slug }:
{
  config,
  inputs,
  lib,
  pkgs,
  user,
  ...
}:
let
  optionName = "flow${slug}";
  cfg = config.criomosHome.${optionName};
  places = config.criomosHome.nexusPlaces;
  # The isolated roots this version runs under, when it runs isolated.
  isolated = cfg.isolation != null;
  roots = config.criomosHome.isolatedRoots.${cfg.isolation};
  isolatedCommand = import ../../../../lib/isolated-command.nix { inherit lib pkgs; };
  system = pkgs.stdenv.hostPlatform.system;
  home = config.home.homeDirectory;
  sizeAtLeast = (import ../../../../lib/horizon-user.nix { inherit lib; }).sizeAtLeast user.size;
  # The hook command every Claude flow this Nexus launches runs, one path
  # across versions; Home points it at the version holding stableHook.
  stableHookPath = ".local/bin/flow-hook";
  # Flow <version>, built once: its executable holds no configuration. Its
  # daemon is the source input's: by default this version's own.
  runtime = inputs.${cfg.source}.packages.${system}.default;
  # translator's nexus-configure, the one tool that compiles a place written
  # in datom into the place file every Nexus reads at start.
  nexusConfigure = inputs.${cfg.source}.packages.${system}.nexus-configure;
  # Place is deployment location data, encoded by the translator.
  text = value: "«${value}»";
  # The place file of this version's place, where the Nexus reads it: under
  # the user's configuration home, written at activation (it holds the user's
  # runtime directory).
  placeDirectory = "${if isolated then roots.configHome else config.xdg.configHome}/nexus/${cfg.place}";
  placeFile = "${placeDirectory}/flow-nexus.signal";
  # The native prompt-receipt wait, beside the place file: one positive
  # integer Datom, the milliseconds a launch observes for the native receipt
  # of its prompt after the transport accepts it. A daemon that requires it
  # refuses to start without it; one that does not read it ignores it.
  receiptWaitFile = "${placeDirectory}/flow-nexus-native-prompt-receipt-wait-ms.datom";
  # The configuration home of this version's clients: its
  # nexus/flow-nexus.datom names this version's place, and the place file it
  # names is the one Home wrote, reached through a link that is read at run
  # time, so the clients and the Nexus hold one place.
  placeConfiguration =
    pkgs.runCommand "flow-${slug}-place-configuration" { } ''
      mkdir -p $out/nexus/${cfg.place}
      echo '{ ${cfg.place} }' > $out/nexus/flow-nexus.datom
      ln -s ${cfg.clientPlaceFile} $out/nexus/${cfg.place}/flow-nexus.signal
    '';
  # The <version> clients under their versioned names, reaching this
  # version's place: `flow-<version> Metaflows` is `flow
  # Metaflows` with the configuration naming this version's place.
  versionedCli =
    name: raw:
    pkgs.writeShellScript name ''
      XDG_CONFIG_HOME=${placeConfiguration} exec ${cfg.clientRuntime}/bin/${raw} "$*"
    '';
  clients = pkgs.runCommand "flow-${slug}-clients" { } ''
    mkdir -p $out/bin
    ln -s ${versionedCli "flow-${version}" "flow"} $out/bin/flow-${version}
    ln -s ${versionedCli "flow-meta-${version}" "flow-meta"} $out/bin/flow-meta-${version}
  '';
  # The same clients under their bare names, for the PATH of an isolated
  # version's own units and panes, where `flow` is this version's: never
  # installed in Home, so the bare links stay where they are.
  placeCli =
    name: raw:
    pkgs.writeShellScript name ''
      XDG_CONFIG_HOME=${placeConfiguration} exec ${cfg.clientRuntime}/bin/${raw} "$@"
    '';
  placeClients = pkgs.runCommand "flow-${slug}-place-clients" { } ''
    mkdir -p $out/bin
    ln -s ${placeCli "flow" "flow"} $out/bin/flow
    ln -s ${placeCli "flow-meta" "flow-meta"} $out/bin/flow-meta
  '';
  # The place's two directories, as the place file holds them. The runtime
  # directory is the user manager's own %t, /run/user/<uid>; a Lojix activation
  # runs without XDG_RUNTIME_DIR, so the uid names it. The state directory is
  # %S, the configured XDG state home. The directories are shared with every
  # other Nexus at the same place and declared by nexus-places.nix, so the unit
  # names no RuntimeDirectory or StateDirectory that a stop would remove.
  # An isolated version's Runtime and State are its roots' runtime and state
  # roots.
  placeRuntime =
    if isolated then "\${runtimeRoot}/${roots.runtimeHome}" else "\${runtimeRoot}/nexus/${cfg.place}";
  # The place's State by default: an isolated version's state root, else the
  # shared place's state directory. A version may name another
  # (stateDirectory), a Store of its own, its directory made elsewhere.
  defaultPlaceState = if isolated then roots.stateHome else "${config.xdg.stateHome}/nexus/${cfg.place}";
  placeText = "{ ${text cfg.place} ${text placeRuntime} ${text cfg.stateDirectory} }";
  # Written as a regular file, never through a symbolic link, and atomically:
  # a temporary file in the same directory, renamed over the target. In a dry
  # run it is only announced.
  receiptWaitStep = lib.optionalString (cfg.nativePromptReceiptWaitMilliseconds != null) ''
    receiptWaitFile=${lib.escapeShellArg receiptWaitFile}
    receiptWaitDirectory=''${receiptWaitFile%/*}
    if [[ -L $receiptWaitFile || ( -e $receiptWaitFile && ! -f $receiptWaitFile ) ]]; then
      errorEcho "flowPlace${slug}: $receiptWaitFile is a symbolic link or not a regular file"
      exit 1
    fi
    if [[ -v DRY_RUN ]]; then
      echo "write ${toString cfg.nativePromptReceiptWaitMilliseconds} to $receiptWaitFile"
    elif [[ -L $receiptWaitDirectory || ! -d $receiptWaitDirectory || ! -O $receiptWaitDirectory ]]; then
      errorEcho "flowPlace${slug}: $receiptWaitDirectory is not a directory owned by uid $(id -u), or is a symbolic link"
      exit 1
    else
      receiptWaitTemporary="$(mktemp -p "$receiptWaitDirectory" .flow-nexus-native-prompt-receipt-wait-ms.datom.XXXXXX)"
      if ! { printf '%s\n' ${toString cfg.nativePromptReceiptWaitMilliseconds} > "$receiptWaitTemporary" \
          && chmod 0644 "$receiptWaitTemporary" \
          && mv -fT "$receiptWaitTemporary" "$receiptWaitFile"; }; then
        rm -f "$receiptWaitTemporary"
        errorEcho "flowPlace${slug}: could not write $receiptWaitFile"
        exit 1
      fi
      unset receiptWaitTemporary
    fi
    unset receiptWaitFile receiptWaitDirectory
  '';
  allocatorVariables = lib.optionalAttrs (cfg.glibcAllocator != null) {
    MALLOC_ARENA_MAX = toString cfg.glibcAllocator.arenaMaximum;
    MALLOC_MMAP_THRESHOLD_ = toString cfg.glibcAllocator.mmapThreshold;
    MALLOC_TRIM_THRESHOLD_ = toString cfg.glibcAllocator.trimThreshold;
  };
in
{
  options.criomosHome.${optionName} = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = config.criomosHome.flowAgentStack.enable;
    };
    unit = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = "flow-nexus-${slug}";
    };
    runDaemon = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Publish this place’s daemon, clients and place files. Its isolated roots may be retained independently.";
    };
    keepOld = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Whether an activation leaves the running daemon as it is (X-SwitchMethod=keep-old): a changed unit then takes effect at the daemon's next start, and no activation restarts it.";
    };
    place = lib.mkOption {
      type = lib.types.strMatching "[a-z][a-z0-9-]*";
      default = "next";
      description = "The place this version runs at: main, the stable one every flow reports to, next, a candidate with its own memory, or an isolated version's own place.";
    };
    dependencies = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "The units the Nexus wants and starts after: the Curriculum that composes every launch's context and, for an isolated version, its own Herdr server.";
    };
    isolation = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "The isolated root set (criomosHome.isolatedRoots) this version runs under, alone, at a place of its own; null runs it in the user manager's environment at a shared place.";
    };
    stateDirectory = lib.mkOption {
      type = lib.types.strMatching "/.+";
      default = defaultPlaceState;
      defaultText = lib.literalExpression ''if isolation != null then isolatedRoots.<isolation>.stateHome else "''${config.xdg.stateHome}/nexus/<place>"'';
      description = "The place's State, where the Nexus opens its Store (flow.sema), as the place file names it. By default an isolated version's state root, else the shared place's state directory. Another directory is made elsewhere (criomosHome.ownedDirectories) before the place file is written.";
    };
    clientPlaceFile = lib.mkOption {
      type = lib.types.strMatching "/.+";
      default = placeFile;
      defaultText = lib.literalExpression ''"<configuration home>/nexus/<place>/flow-nexus.signal"'';
      description = "The place file this version's clients read, through their configuration's link. By default the daemon's own; another path is written with the same place at the same activation step, so clients built against an earlier location keep their store paths and reach the same place.";
    };
    path = lib.mkOption {
      type = lib.types.nullOr (lib.types.listOf (lib.types.strMatching "/.+"));
      default = null;
      description = "The daemon's PATH, in order, when it runs in the user manager's environment: the Herdr client and the clients it runs, named. Null leaves the user manager's PATH; an isolated version takes its roots' PATH.";
    };
    nativePromptReceiptWaitMilliseconds = lib.mkOption {
      type = lib.types.nullOr lib.types.ints.positive;
      default = null;
      description = "The native prompt-receipt wait in milliseconds, written beside the place file as nexus/<place>/flow-nexus-native-prompt-receipt-wait-ms.datom, a regular file holding the one integer, at the same activation step; null writes nothing.";
    };
    stableHook = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Whether ~/.local/bin/flow-hook is this version's flow-hook executable; the Nexus holds its HarnessHook policy in Memory. One version holds the link at a time.";
    };
    memoryLimit = lib.mkOption {
      type = lib.types.nullOr (
        lib.types.submodule {
          options = {
            maximum = lib.mkOption {
              type = lib.types.str;
              description = "The unit's MemoryMax: the size at which the kernel stops the Nexus.";
            };
            swapMaximum = lib.mkOption {
              type = lib.types.str;
              description = "The unit's MemorySwapMax.";
            };
          };
        }
      );
      default = null;
      description = "The memory the Nexus unit is held to; null holds it to none. It is part of the unit, so it exists only where the unit does.";
    };
    glibcAllocator = lib.mkOption {
      type = lib.types.nullOr (
        lib.types.submodule {
          options = {
            arenaMaximum = lib.mkOption {
              type = lib.types.ints.positive;
              description = "Maximum number of glibc allocation arenas.";
            };
            mmapThreshold = lib.mkOption {
              type = lib.types.ints.unsigned;
              description = "Fixed glibc mmap allocation threshold in bytes.";
            };
            trimThreshold = lib.mkOption {
              type = lib.types.ints.unsigned;
              description = "Fixed glibc heap trimming threshold in bytes.";
            };
          };
        }
      );
      default = null;
      description = "Explicit glibc allocation settings for the Nexus and its children; null preserves glibc defaults.";
    };
    package = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = runtime;
    };
    source = lib.mkOption {
      type = lib.types.str;
      default = "flow-${slug}";
      description = "The Home input whose default and nexus-configure this version runs: by default flow-<slug>. Another names a daemon-only upgrade in place, whose clients stay clientRuntime's.";
    };
    daemonVersion = lib.mkOption {
      type = lib.types.strMatching "[0-9]+[.][0-9]+[.][0-9]+";
      default = version;
      description = "The version of the daemon the source input builds, as the unit describes it: by default this version's own.";
    };
    clientRuntime = lib.mkOption {
      type = lib.types.package;
      default = runtime;
      description = "The Flow build whose flow, flow-meta and flow-hook this version's clients run. By default the daemon's own; an earlier build keeps the clients' store paths, and every PATH that names them, across a daemon-only revision or a daemon-only upgrade in place (source).";
    };
    clients = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = clients;
    };
    placeConfiguration = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = placeConfiguration;
      description = "A configuration home whose nexus/flow-nexus.datom names this version's place: its clients read their place from it.";
    };
    placeClients = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = placeClients;
      description = "This version's clients under the bare names flow and flow-meta, for an isolated version's own PATH; never installed in Home.";
    };
    hook = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = "${cfg.clientRuntime}/bin/flow-hook";
      description = "This version's own flow-hook, the sibling of its daemon: the hook its Memory's HarnessHook names, or the one it uses while that names none.";
    };
  };
  config = lib.mkIf (sizeAtLeast "Min" && cfg.enable) {
    assertions =
      if isolated then
        [
          {
            assertion = config.criomosHome ? isolatedRoots && config.criomosHome.isolatedRoots ? ${cfg.isolation};
            message = "criomosHome.${optionName}.isolation ${cfg.isolation} is not one of criomosHome.isolatedRoots.";
          }
          {
            assertion = !(builtins.elem cfg.place places.places);
            message = "criomosHome.${optionName}.place ${cfg.place} is a shared place; an isolated version runs at a place of its own.";
          }
          {
            assertion = !cfg.stableHook;
            message = "criomosHome.${optionName}: an isolated version holds no bare flow-hook link.";
          }
          {
            assertion = cfg.path == null;
            message = "criomosHome.${optionName}.path: an isolated version takes its roots' PATH.";
          }
        ]
      else
        [
          {
            assertion = builtins.elem cfg.place places.places;
            message = "criomosHome.${optionName}.place ${cfg.place} is not one of criomosHome.nexusPlaces.places.";
          }
        ];
    home.packages = lib.mkIf cfg.runDaemon [ clients ];
    # The place file the Nexus and its clients read, written at every
    # activation: it holds the user's runtime directory, /run/user/<uid>/...,
    # which no declaration holds, and with no place file the Nexus refuses to
    # start. It is written before the units are reloaded, so a Nexus that
    # restarts at the switch finds it. An isolated version's place file lies
    # under its roots' configuration home, an owned directory, so it is
    # written after the step that makes the owned directories.
    home.activation.${"flowPlace${slug}"} = lib.mkIf cfg.runDaemon (
      lib.hm.dag.entryBetween [ "reloadSystemd" ]
        ([ "writeBoundary" ] ++ lib.optional isolated config.criomosHome.ownedDirectories.step)
        (
          ''
          runtimeRoot="/run/user/$(id -u)"
          placeDatom="$(mktemp)"
          printf '%s\n' "${placeText}" > "$placeDatom"
          ${lib.optionalString (!isolated) "run mkdir -p ${lib.escapeShellArg placeDirectory}"}
          run ${nexusConfigure}/bin/nexus-configure "Compile.{ «$placeDatom» «${placeFile}» }"
          ${lib.optionalString (cfg.clientPlaceFile != placeFile) ''
            run mkdir -p ${lib.escapeShellArg (dirOf cfg.clientPlaceFile)}
            run ${nexusConfigure}/bin/nexus-configure "Compile.{ «$placeDatom» «${cfg.clientPlaceFile}» }"
          ''}          rm -f "$placeDatom"
          ''
          + receiptWaitStep
        )
    );
    home.file = lib.mkIf (cfg.runDaemon && cfg.stableHook) {
      ${stableHookPath}.source = "${runtime}/bin/flow-hook";
    };
    systemd.user.services.${cfg.unit} = lib.mkIf cfg.runDaemon {
      Unit = {
        Description = "Flow Nexus ${cfg.daemonVersion} at ${cfg.place}";
        # The Nexus composes every launch's context through Curriculum
        # (ComposeStartup at Start, wake and resume); without it no flow starts.
        Wants = cfg.dependencies;
        After = cfg.dependencies ++ [ places.unit ];
      } // lib.optionalAttrs cfg.keepOld {
        X-SwitchMethod = "keep-old";
      };
      Service = {
        # Started once both its sockets listen: READY=1.
        Type = "notify";
        WorkingDirectory = if isolated then roots.workingDirectory else "%h";
        # Isolated, the daemon sees its roots and nothing else; NOTIFY_SOCKET
        # is passed so its READY=1 reaches systemd.
        ExecStart =
          if isolated then
            isolatedCommand {
              variables = roots.environment // allocatorVariables;
              passed = [ "NOTIFY_SOCKET" ] ++ roots.passed;
              argv = [
                "${runtime}/bin/flow-nexus-daemon"
                cfg.place
              ];
            }
          else
            "${runtime}/bin/flow-nexus-daemon ${cfg.place}";
        Restart = "on-failure";
        RestartSec = "100ms";
      }
      // lib.optionalAttrs ((cfg.glibcAllocator != null || cfg.path != null) && !isolated) {
        Environment = lib.mapAttrsToList (name: value: "${name}=${value}") (
          allocatorVariables // lib.optionalAttrs (cfg.path != null) { PATH = lib.concatStringsSep ":" cfg.path; }
        );
      }
      // lib.optionalAttrs (cfg.memoryLimit != null) {
        MemoryMax = cfg.memoryLimit.maximum;
        MemorySwapMax = cfg.memoryLimit.swapMaximum;
      };
      Install.WantedBy = [ "default.target" ];
    };
  };
}
