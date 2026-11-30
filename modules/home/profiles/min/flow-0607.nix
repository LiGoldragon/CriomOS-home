# The Flow writer at main. Home gives the opened store one owner and the
# writer brings its matching clients and hook. See the stopped-store guard.
{ config, lib, ... }:
let
  cohort = import ../../../../lib/flow-0607-cohort.nix;
in
{
  imports = [
    (import ./flow-handoff.nix (cohort // {
      action = "seal";
      selected = cohort.arrival;
    }))
    (import ./flow-nexus-place.nix {
      version = "0.60.7";
      slug = "0607";
    })
    ./flow-current.nix
  ];

  criomosHome.flow0607 = {
    place = "main";
    stableHook = true;
    glibcAllocator = {
      arenaMaximum = 2;
      mmapThreshold = 1048576;
      trimThreshold = 131072;
    };
    # The Nexus at main is held to 3G of memory and no swap, so the kernel
    # stops a runaway Nexus at that size.
    memoryLimit = {
      maximum = "3G";
      swapMaximum = "0";
    };
  };

  systemd.user.services.${config.criomosHome.flow0607.unit}.Unit.X-SwitchMethod = "keep-old";

  home.packages = [ config.criomosHome.flow0607.clients ];

  # The bare flow and flow-meta reach the current Nexus (flow-current.nix);
  # this version's own clients stay as flow-old and flow-meta-old.
  home.file.".local/bin/flow".source = config.lib.file.mkOutOfStoreSymlink
    "${config.criomosHome.flowCurrent.directory}/${config.criomosHome.flowCurrent.flow}";
  home.file.".local/bin/flow-meta".source = config.lib.file.mkOutOfStoreSymlink
    "${config.criomosHome.flowCurrent.directory}/${config.criomosHome.flowCurrent.flowMeta}";
  home.file.".local/bin/flow-old".source = "${config.criomosHome.flow0607.package}/bin/flow";
  home.file.".local/bin/flow-meta-old".source = "${config.criomosHome.flow0607.package}/bin/flow-meta";

  xdg.configFile."nexus/flow-nexus.datom" = lib.mkIf (config.criomosHome.flow0607.place == "main") {
    source = "${config.criomosHome.flow0607.placeConfiguration}/nexus/flow-nexus.datom";
  };
}
