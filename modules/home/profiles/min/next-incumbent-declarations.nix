{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.criomosHome.nextIncumbentDeclarations;
  system = pkgs.stdenv.hostPlatform.system;
  home = config.home.homeDirectory;
  configRoot = "${home}/.config/nexus-next-probe";
  stateRoot = "${home}/.local/state/nexus/next-probe";
  runtimeRoot = "%t/nexus/next-probe";
  flow = inputs.flow-next-incumbent.packages.${system}.default;
  herdr = inputs.herdr-next-incumbent.packages.${system}.herdr.overrideAttrs (previous: {
    patches = (previous.patches or [ ]) ++ [
      ../../../../patches/herdr/next-9eb5/codex-executable-selection.patch
    ];
  });
  # Prefixing env is deliberate: the live transient unit starts from a clean
  # environment. The place file and roots stay external and are not written.
  command =
    tail:
    lib.concatStringsSep " " (
      [
        "/run/current-system/sw/bin/env"
        "-i"
        "HOME=${stateRoot}/home"
        "XDG_CONFIG_HOME=${configRoot}"
        "XDG_RUNTIME_DIR=${runtimeRoot}"
        "XDG_STATE_HOME=${stateRoot}"
        "PATH=${configRoot}/bin:${home}/.local/bin:${home}/.nix-profile/bin:/run/current-system/sw/bin"
      ]
      ++ tail
    );
  service = description: workingDirectory: execStart: {
    # There is no Install section, no alias, and no edge to a transient unit
    # or an enabling target. This file is not authority to hand over a place.
    Unit = {
      Description = description;
      RefuseManualStart = true;
      # An independent guard against an accidental dependency starting either
      # definition. No module creates this file; a future handover is separate.
      ConditionPathExists = "${runtimeRoot}/allow-versioned-unit-start";
    };
    Service = {
      Type = "exec";
      ExecStart = execStart;
      WorkingDirectory = workingDirectory;
      Restart = "no";
      KillMode = "control-group";
      Slice = "app.slice";
    };
  };
  client =
    commandName:
    pkgs.writeShellScriptBin "${commandName}-8e35" ''
      export XDG_CONFIG_HOME=${lib.escapeShellArg configRoot}
      exec ${flow}/bin/${commandName} "$@"
    '';
in
{
  options.criomosHome.nextIncumbentDeclarations.enable = lib.mkEnableOption ''
    stand-alone inactive declarations for the exact NEXT Flow and Herdr versions
  '';

  config = lib.mkIf cfg.enable {
    systemd.user.services.flow-nexus-8e35 =
      service "NEXT Flow Nexus 8e35 (definition only)" stateRoot
        (command [
          "${flow}/bin/flow-nexus-daemon"
          "next"
        ]);
    systemd.user.services.herdr-9eb5 =
      service "NEXT Herdr 9eb5 (definition only)" "${stateRoot}/probe-source/workspace"
        (command [
          "${herdr}/bin/herdr"
          "--session"
          "next-probe"
          "server"
        ]);

    # The bare and -old links remain owned by flowCurrent and flow-0606.
    # These additional raw client names use the same binary and place as the
    # incumbent bare wrapper; no managed file replaces either wrapper.
    home.packages = map client [
      "flow"
      "flow-meta"
    ];
  };
}
