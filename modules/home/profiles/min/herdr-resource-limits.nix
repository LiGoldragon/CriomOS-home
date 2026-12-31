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
  dropIn = unit: lim: lib.nameValuePair "systemd/user/${unit}.d/${policy.dropIn}" {
    text = lib.generators.toINI { } {
      Service = {
        CPUQuota = "${toString lim.cpuQuotaPercent}%";
        CPUWeight = toString policy.cpuWeight;
        IOWeight = toString policy.ioWeight;
        MemoryHigh = "${toString lim.memoryHighMiB}M";
      };
    };
  };
in
{
  config = lib.mkIf ((config.criomosHome.flowAgentStack.enable or false) && portable && !builder && !largeAi && fits) {
    xdg.configFile = lib.mapAttrs' dropIn policy.units;
  };
}
