{ pkgs, inputs, ... }:
let
  inherit (pkgs) lib;
  system = pkgs.stdenv.hostPlatform.system;
  flowPackages = inputs.flow-0984-side.packages.${system};
  curriculumInput = inputs.curriculum-0984-side;
  curriculumWorkspace = curriculumInput.inputs.base.lib.workspace.${system} {
    cargoNix = curriculumInput.outPath + "/Cargo.nix";
  };
  curriculum = curriculumWorkspace.binaries "curriculum" [
    "default"
    "datom"
  ];
  lane = builtins.fromJSON (builtins.readFile ./lane.json);
  herdr = pkgs.writeShellScriptBin "herdr" ''
    export XDG_CONFIG_HOME="''${FLOW_SIDE_HERDR_ROOT:?}"
    export XDG_RUNTIME_DIR="''${FLOW_SIDE_USER_RUNTIME:?}"
    exec ${lib.escapeShellArg lane.herdr.executable} "$@"
  '';
  settings = pkgs.writeText "flow-side-lane.json" (
    builtins.toJSON (
      lane
      // {
        flow = "${flowPackages.default}/bin";
        configure = "${flowPackages.nexus-configure}/bin/nexus-configure";
        curriculum = "${curriculum}/bin/curriculum-nexus";
        roles = "${inputs.curriculum-0670}/roles.datom";
        env = "${pkgs.coreutils}/bin/env";
        systemdRun = "${pkgs.systemd}/bin/systemd-run";
        systemctl = "${pkgs.systemd}/bin/systemctl";
        refresh = "${pkgs.coreutils}/bin/true";
        path = lib.makeBinPath [
          herdr
          pkgs.coreutils
        ];
      }
    )
  );
in
pkgs.writeShellScriptBin lane.place ''
  exec ${pkgs.python3}/bin/python3 -I ${./lane.py} ${settings} "$@"
''
