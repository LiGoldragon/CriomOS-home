final: prev:
let
  source = builtins.fromJSON (builtins.readFile ./source.json);
  cxxbridge = final.rustPlatform.buildRustPackage {
    inherit (source) pname version;
    src = final.fetchurl {
      name = "${source.pname}-${source.version}.tar.gz";
      inherit (source) url sha256;
    };
    cargoLock.lockFile = ./Cargo.lock;
  };
in
{
  # Corrosion finds the exact pinned cxxbridge without invoking cargo install
  # against Taskwarrior's separate package set.
  taskwarrior3 = prev.taskwarrior3.overrideAttrs (old: {
    cmakeFlags = (old.cmakeFlags or [ ]) ++ [
      (final.lib.cmakeFeature "INSTALLED_CXXBRIDGE" "${cxxbridge}/bin/cxxbridge")
    ];

    # Keep every case and the suite's existing per-command deadlines.
    preInstallCheck = (old.preInstallCheck or "") + ''
      export CTEST_PARALLEL_LEVEL=${toString source.installCheckParallelism}
    '';
  });
}
