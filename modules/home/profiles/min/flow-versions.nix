# The one place where the Flow versions that run, and what each bare name
# points at, are declared (vision:criomos-nexus-development:0).
#
# Every version is its own unit, flow-nexus-<version>, with its own CLIs,
# flow-<version> and flow-meta-<version>, on its own sockets and Store
# (flow-version.nix). The bare names are wrappers alone: each is a link in
# ~/.local/bin to one version's CLI, `flow` and `flow-meta` to one version,
# `flow-next` and `flow-meta-next` to another. A switch moves a wrapper and
# changes no unit's file, so every unit keeps running. Adding a version adds
# its unit; removing one stops its unit alone.
#
# A version is added by one entry here and one flake input of its own,
# flow-<version> spelled with hyphens (a flake input path holds no
# period), locked at that version's commit.
{ config, lib, ... }:
let
  cfg = config.criomosHome.flowVersions;
  wrappers = config.criomosHome.flowWrappers;
  # The meta wrapper beside each wrapper: flow → flow-meta,
  # flow-next → flow-meta-next.
  metaName = name: "flow-meta" + lib.removePrefix "flow" name;
in
{
  imports = [
    # Flow 0.60.10, first deployed as flow-nexus-0609 (Flow 0.60.9) at the
    # place v0609. It keeps that place, its Store (store-a8481a11), its Herdr
    # session v0609 and its clients' revision, so the panes of the session
    # it drives and every store path they hold stay as they are; its unit
    # alone takes the version's name.
    (import ./flow-version.nix {
      version = "0.60.10";
      slug = "0609";
      place = "v0609";
      input = "flow-0609";
      clientsInput = "flow-0609-clients";
      storeName = "store-a8481a11";
      sharedAppServer = true;
      isolatedClientPlaceFile = true;
    })
    # v0609's tracked Curriculum, beside the sealed one 0.60.10 is
    # configured with.
    ./flow-0609-tracked-curriculum.nix
    # Flow 0.62.2, at the place next (vision:versioning:0, "Places"): the
    # place a new version is tested at beside the stable one, with its own
    # sockets, Store, Herdr session and Curriculum. A later Flow revision
    # takes this entry and keeps the place, so it opens the same Store and
    # drives the same Herdr session. Its Memory starts unconfigured; its
    # bootstrap configures it once.
    (import ./flow-version.nix {
      version = "0.62.2";
      slug = "0.62.2";
      place = "next";
      input = "flow-0-62-2";
      # The flow MCP beside each of its threads (vision:flow-mcp:0).
      flowMcpInput = "flow-mcp";
    })
  ];

  options.criomosHome.flowVersions = lib.mkOption {
    type = lib.types.attrsOf (
      lib.types.submodule {
        options = {
          clients = lib.mkOption {
            type = lib.types.package;
            description = "The version's CLIs, bin/flow-<version> and bin/flow-meta-<version>.";
          };
          unit = lib.mkOption {
            type = lib.types.str;
            description = "The version's unit, flow-nexus-<version>.";
          };
        };
      }
    );
    default = { };
    description = "The Flow versions that run, each set by its own flow-version.nix.";
  };

  options.criomosHome.flowWrappers = lib.mkOption {
    type = lib.types.attrsOf lib.types.str;
    default = { };
    description = "Each bare name, flow or flow-<suffix>, and the version it points at; its meta wrapper, flow-meta or flow-meta-<suffix>, points at the same version.";
  };

  config = {
    criomosHome.flowWrappers = {
      flow = "0.60.10";
      flow-next = "0.62.2";
    };

    assertions = lib.mapAttrsToList (name: version: {
      assertion = (name == "flow" || lib.hasPrefix "flow-" name) && cfg ? ${version};
      message = "criomosHome.flowWrappers.${name}: a wrapper is flow or flow-<suffix>, and ${version} is not one of criomosHome.flowVersions.";
    }) wrappers;

    home.file = lib.mkMerge (
      lib.mapAttrsToList (
        name: version:
        lib.mkIf (cfg ? ${version}) {
          ".local/bin/${name}".source = "${cfg.${version}.clients}/bin/flow-${version}";
          ".local/bin/${metaName name}".source = "${cfg.${version}.clients}/bin/flow-meta-${version}";
        }
      ) wrappers
    );
  };
}
