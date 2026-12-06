# Include only in the approved matched Home cohort. These values are data, not module defaults.
{ config, lib, pkgs, ... }:
let
  data = builtins.fromJSON (builtins.readFile ./orchestrate-production.json);
  deployment = pkgs.writeText "orchestrate-v1-deployment.datom"
    "{ ${toString data.seed.nodes} ${toString data.seed.depth} }\n";
  cfg = config.criomosHome.orchestrate;
  scopedClients = builtins.fromJSON (builtins.readFile ./orchestrate-scoped-clients.json);
in {
  # Expose the named declared clients separately from Home's aggregate profile.
  # A target-local cut can bind precisely these links after admission is safe.
  home.file = builtins.listToAttrs (map (binding:
    lib.nameValuePair binding.destination {
      source = "${cfg.${binding.bundle}}/bin/${binding.executable}";
    }
  ) scopedClients);
  criomosHome.orchestrate = {
    inherit (data) place stateDirectory launch restart;
    deploymentFile = toString deployment;
  };
}
