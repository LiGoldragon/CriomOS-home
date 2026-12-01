# Flow 0.60.8 beside the writer at main, at a place of its own, v0608, alone.
# It runs under its own roots: HOME, XDG configuration, state and runtime
# roots and PATH, under env -i. It drives its own Herdr server, session
# v0608, and composes through its own Curriculum, the one its flake pins.
# It reaches no unit, socket, directory or link of the incumbent, and falls
# back to none: the bare flow, flow-meta and flow-hook stay where
# flow-current.nix and flow-0607.nix put them.
#
# Its Memory starts unconfigured. Its Nexus configuration, applied with
# flow-meta-0.60.8 before any launch, names this Curriculum's socket
# (criomosHome.curriculumInstances.v0608.socket, under the user's runtime
# directory) and this Herdr session's name (v0608); Home holds no policy.
#
# Home imports this module only when it has a flow-0608 input
# (modules/home/default.nix), so without one nothing here is evaluated.
{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  place = "v0608";
  system = pkgs.stdenv.hostPlatform.system;
  flow = config.criomosHome.flow0608;
  stateRoot = "${config.xdg.stateHome}/nexus/${place}";
  beliefs = inputs.primary.inputs;
in
{
  imports = [
    ./isolated-roots.nix
    ./herdr-sessions.nix
    ./curriculum-instances.nix
    (import ./flow-nexus-place.nix {
      version = "0.60.8";
      slug = "0608";
    })
  ];

  criomosHome.flow0608 = {
    inherit place;
    isolation = place;
    stableHook = false;
    # Its own Curriculum and Herdr server, and nothing of the incumbent's.
    dependencies = [
      "${config.criomosHome.curriculumInstances.${place}.unit}.service"
      "${config.criomosHome.herdrSessions.${place}.unit}.service"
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

  # One root set for the Nexus and the Herdr server it drives, so both read
  # one XDG_CONFIG_HOME and the session's socket is where Flow looks for it.
  # PATH holds this version's bare clients first, then the pinned Herdr, and
  # no ~/.local/bin, where the bare links are.
  criomosHome.isolatedRoots = lib.mkIf flow.enable {
    ${place} = {
      home = "${stateRoot}/home";
      configHome = "${config.xdg.configHome}/nexus-${place}";
      stateHome = stateRoot;
      runtimeHome = "nexus/${place}";
      path = [
        "${flow.placeClients}/bin"
        "${config.criomosHome.herdrSessions.${place}.package}/bin"
        "${config.home.profileDirectory}/bin"
        "/run/wrappers/bin"
        "/run/current-system/sw/bin"
      ];
    };
  };

  # The stock Herdr 0.8.2 (9eb5214), unpatched.
  criomosHome.herdrSessions = lib.mkIf flow.enable {
    ${place} = {
      package = inputs.herdr-0608.packages.${system}.herdr;
      roots = place;
    };
  };

  # The Curriculum this Flow's flake pins, on immutable context: the belief
  # sources Home's lock holds, with nothing to refresh, and the roles that
  # Curriculum revision declares. It reads the flow records in the workspace.
  criomosHome.curriculumInstances = lib.mkIf flow.enable {
    ${place} = {
      package = inputs.flow-0608.packages.${system}.curriculum;
      runtimeHome = "nexus/${place}/curriculum-runtime";
      psychesRepository = "${beliefs.psyche-belief}";
      mindContext = "${beliefs.mind-belief}";
      fieldContext = "${beliefs.field-belief}";
      refreshProgram = "${pkgs.coreutils}/bin/true";
      rolesFile = "${inputs.flow-0608.inputs.curriculum}/roles.datom";
      recordsDirectory = "${config.home.homeDirectory}/primary/flows";
    };
  };
}
