{ config, horizon, lib, specialArgs, ... }:
let
  policy = builtins.fromJSON (builtins.readFile ./herdr-resource-limits.json);
  node = horizon.node;
  portable = (node.batteryPowerPolicy or null) != null;
  builder = node.isRemoteNixBuilder or false;
  largeAi = node.behavesAs.largeAi or false;
  ramGib = node.machine.hardware.ramGib or null;
  ceiling = specialArgs.osConfig.criomos.memoryCeiling or { };
  userCapacityMiB =
    if ramGib == null then null else
    let
      physicalMiB = ramGib * 1024;
    in if ceiling.enable or false then physicalMiB * ceiling.userShare / 100 else physicalMiB;
  plannedMiB = lib.foldl' (sum: unit: sum + unit.memoryHighMiB) 0 (lib.attrValues policy.units);
  fits = userCapacityMiB != null && plannedMiB + policy.unallocatedMiB <= userCapacityMiB;
  # Weight alone reserves no memory and does not depend on the old servers fitting.
  weighted = { CPUWeight = toString policy.cpuWeight; };
  limits = _: lim: weighted // {
    CPUQuota = "${toString lim.cpuQuotaPercent}%";
    IOWeight = toString policy.ioWeight;
    MemoryHigh = "${toString lim.memoryHighMiB}M";
  };
  dropIn = unit: settings: lib.nameValuePair "systemd/user/${unit}.d/${policy.dropIn}" {
    text = lib.generators.toINI { } { Service = settings; };
  };
in
{
  config = lib.mkIf ((config.criomosHome.flowAgentStack.enable or false) && portable && !builder && !largeAi) {
    xdg.configFile = lib.mapAttrs' dropIn (
      lib.genAttrs policy.cpuWeightOnly (_: weighted)
      // lib.optionalAttrs fits (lib.mapAttrs limits policy.units)
    );
  };
}
