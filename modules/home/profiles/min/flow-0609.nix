# Flow 0.60.9 beside the writer at main, at a place of its own, v0609, alone.
# It runs under its own roots: HOME, XDG configuration, state and runtime
# roots and PATH, under env -i. It drives its own Herdr server, session
# v0609, and composes through its own Curriculum, the one its flake pins.
# It reaches no unit, socket, directory or link of the incumbent, and falls
# back to none: the bare flow, flow-meta and flow-hook stay where
# flow-current.nix and flow-0607.nix put them.
#
# Its Memory starts unconfigured. Home declares the part of its typed Nexus
# configuration that selects its dependencies (nexusConfiguration):
# CurriculumNexusPath, this Curriculum's socket; HerdrSessionName, v0609; and
# HerdrConfigRoot, the Herdr server's own configuration root, a directory
# beside the place's configuration home and not it. Flow sets XDG_CONFIG_HOME
# from HerdrConfigRoot on its Herdr child commands only; the daemon's own
# environment names no Herdr root, so the session is found from the datom or
# not at all. The rest of the configuration is policy, not Home's.
#
# The three values are written at every activation, as the place file is (the
# Curriculum socket lies under the user's runtime directory, which no
# declaration holds), to nexusConfiguration.file in the place's configuration
# home. How 0.60.9 receives its initial typed datom is not yet published: that
# file and its shape await the implementer's word on the consumer path.
#
# Home imports this module only when it has a flow-0609 input
# (modules/home/default.nix), so without one nothing here is evaluated.
{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  place = "v0609";
  system = pkgs.stdenv.hostPlatform.system;
  flow = config.criomosHome.flow0609;
  selection = flow.nexusConfiguration;
  stateRoot = "${config.xdg.stateHome}/nexus/${place}";
  configHome = "${config.xdg.configHome}/nexus-${place}";
  beliefs = inputs.primary.inputs;
  absolute = lib.types.strMatching "/.+";
  text = value: "«${value}»";
  # The three values in their Configure.Nexus field order, each under its
  # field's type.
  selectionText = lib.concatStringsSep " " [
    "{ CurriculumNexusPath.${text "\${runtimeRoot}/${selection.curriculumNexusPath}"}"
    "HerdrSessionName.${text selection.herdrSessionName}"
    "HerdrConfigRoot.${text selection.herdrConfigRoot} }"
  ];
in
{
  imports = [
    ./isolated-roots.nix
    ./herdr-sessions.nix
    ./curriculum-instances.nix
    (import ./flow-nexus-place.nix {
      version = "0.60.9";
      slug = "0609";
    })
  ];

  options.criomosHome.flow0609.nexusConfiguration = {
    curriculumNexusPath = lib.mkOption {
      type = lib.types.strMatching "[^/].*";
      default = config.criomosHome.curriculumInstances.${place}.socket;
      description = "CurriculumNexusPath: the dedicated Curriculum's socket, as a path under the user's runtime directory; written absolute.";
    };
    herdrSessionName = lib.mkOption {
      type = lib.types.strMatching "[A-Za-z0-9._-]+";
      default = place;
      description = "HerdrSessionName: the dedicated Herdr server's named session.";
    };
    herdrConfigRoot = lib.mkOption {
      type = absolute;
      default = "${configHome}-herdr";
      description = "HerdrConfigRoot: the dedicated Herdr server's XDG_CONFIG_HOME, which Flow sets on its Herdr child commands only.";
    };
    file = lib.mkOption {
      type = absolute;
      readOnly = true;
      default = "${configHome}/nexus/${place}/configure-nexus.datom";
      description = "Where the three values are written, pending the implementer's word on how 0.60.9 reads its initial typed datom.";
    };
  };

  config = {
    criomosHome.flow0609 = {
      inherit place;
      isolation = place;
      stableHook = false;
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

    # The Nexus's own roots, which its Herdr server shares but for its
    # configuration root. XDG_CONFIG_HOME holds the place file,
    # nexus/v0609/flow-nexus.signal, which the daemon reads at start. PATH
    # holds this version's bare clients first, then the pinned Herdr client
    # Flow runs its Herdr commands with, and no ~/.local/bin, where the bare
    # links are.
    criomosHome.isolatedRoots = lib.mkIf flow.enable {
      ${place} = {
        home = "${stateRoot}/home";
        inherit configHome;
        stateHome = stateRoot;
        runtimeHome = "nexus/${place}";
        path = [
          "${flow.placeClients}/bin"
          "${config.criomosHome.herdrSessions.${selection.herdrSessionName}.package}/bin"
          "${config.home.profileDirectory}/bin"
          "/run/wrappers/bin"
          "/run/current-system/sw/bin"
        ];
      };
    };

    # The stock Herdr 0.8.2 (9eb5214), unpatched, at the configuration root
    # the datom names.
    criomosHome.herdrSessions = lib.mkIf flow.enable {
      ${selection.herdrSessionName} = {
        package = inputs.herdr-0609.packages.${system}.herdr;
        roots = place;
        configRoot = selection.herdrConfigRoot;
      };
    };

    # The Curriculum this Flow's flake pins, on immutable context: the belief
    # sources Home's lock holds, with nothing to refresh, and the roles that
    # Curriculum revision declares. It reads the flow records in the workspace.
    criomosHome.curriculumInstances = lib.mkIf flow.enable {
      ${place} = {
        package = inputs.flow-0609.packages.${system}.curriculum;
        runtimeHome = "nexus/${place}/curriculum-runtime";
        psychesRepository = "${beliefs.psyche-belief}";
        mindContext = "${beliefs.mind-belief}";
        fieldContext = "${beliefs.field-belief}";
        refreshProgram = "${pkgs.coreutils}/bin/true";
        rolesFile = "${inputs.flow-0609.inputs.curriculum}/roles.datom";
        recordsDirectory = "${config.home.homeDirectory}/primary/flows";
      };
    };

    # The three values, written beside the place file at every activation;
    # the runtime root is the user manager's %t, named by the uid since a
    # Lojix activation runs without XDG_RUNTIME_DIR.
    home.activation.flowNexusSelection0609 = lib.mkIf flow.enable (
      lib.hm.dag.entryBetween [ "reloadSystemd" ] [ "writeBoundary" ] ''
        runtimeRoot="/run/user/$(id -u)"
        selectionDatom="$(mktemp)"
        printf '%s\n' "${selectionText}" > "$selectionDatom"
        run ${pkgs.coreutils}/bin/install -D -m 0600 "$selectionDatom" "${selection.file}"
        rm -f "$selectionDatom"
      ''
    );
  };
}
