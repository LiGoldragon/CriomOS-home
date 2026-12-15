{
  config,
  horizon,
  inputs,
  lib,
  pkgs,
  user,
  ...
}:
let
  inherit (horizon.node) behavesAs;
  sizeAtLeast = (import ../../../../lib/horizon-user.nix { inherit lib; }).sizeAtLeast user.size;
  actions = config.lib.niri.actions;
  listenerPackages = inputs.listener.packages.${pkgs.stdenv.hostPlatform.system};
  listener = listenerPackages.default;
  placeName = "listener";
  publicationCapacity = 256;
  pairAdmission = [
    "70000"
    "8388608"
    "25"
    "1048576"
    "64"
  ];

  pasteArguments = [
    "--mode"
    "paste"
    "--injector"
    "dotool"
    "--chord"
    "ctrl+v"
    "--chord-for"
    "foot=ctrl+shift+v"
    "--chord-for"
    "kitty=ctrl+shift+v"
    "--chord-for"
    "Alacritty=ctrl+shift+v"
    "--chord-for"
    "com.mitchellh.ghostty=ctrl+shift+v"
    "--settle"
    "200"
  ];
  pasteProgram = pkgs.writeShellScript "listener-paste-niri" ''
    export DOTOOL_XKB_LAYOUT=${lib.escapeShellArg config.programs.niri.settings.input.keyboard.xkb.layout}
    exec ${listenerPackages.listener-paste}/bin/listener-paste ${lib.escapeShellArgs pasteArguments}
  '';
  copyProgram = "${pkgs.wl-clipboard}/bin/wl-copy";
  secretProgram = pkgs.writeShellScript "listener-read-secret" ''
    exec ${pkgs.gopass}/bin/gopass show -o "$1"
  '';

  initialConfiguration = pkgs.writeText "listener-initial.datom" (
    lib.replaceStrings
      [ "@PASTE@" "@COPY@" "@SECRET@" "@WORDING@" ]
      [
        (toString pasteProgram)
        copyProgram
        (toString secretProgram)
        (builtins.readFile "${inputs.listener}/crates/listener-memory/upgrade/wording-1.2.datom")
      ]
      (builtins.readFile ./listener-initial.datom)
  );

  nexus = pkgs.writeShellScript "listener-start-nexus" ''
    set -eu
    if [[ -e "$LISTENER_STATE_DIRECTORY/listener.matrix" || -e "$LISTENER_STATE_DIRECTORY/listener.memory" ]]; then
      exec ${listener}/bin/listener-nexus 'Open.${toString publicationCapacity}'
    fi
    configuration=$(<${initialConfiguration})
    configuration="''${configuration//%STATE%/"$LISTENER_STATE_DIRECTORY"}"
    exec ${listener}/bin/listener-nexus "Create.{ ${toString publicationCapacity} $configuration }"
  '';

  pair = pkgs.writeShellScript "listener-start-pair" ''
    set -eu
    export LISTENER_STATE_DIRECTORY="''${XDG_STATE_HOME:-$HOME/.local/state}/nexus/${placeName}"
    exec ${listener}/bin/listener-pair \
      "{ ${placeName} «$XDG_RUNTIME_DIR/nexus/${placeName}» «$LISTENER_STATE_DIRECTORY» }" \
      ${nexus} ${listener}/bin/listener-translator ${lib.escapeShellArgs pairAdmission}
  '';

  startDictationServices = pkgs.writeShellScript "criomos-start-dictation-services" ''
    set -eu
    ${pkgs.systemd}/bin/systemctl --user import-environment \
      DISPLAY WAYLAND_DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_TYPE XDG_RUNTIME_DIR \
      HYPRLAND_INSTANCE_SIGNATURE NIRI_SOCKET SWAYSOCK XKB_DEFAULT_LAYOUT XKB_DEFAULT_VARIANT \
      DBUS_SESSION_BUS_ADDRESS
    ${pkgs.dbus}/bin/dbus-update-activation-environment --systemd \
      DISPLAY WAYLAND_DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_TYPE XDG_RUNTIME_DIR \
      HYPRLAND_INSTANCE_SIGNATURE NIRI_SOCKET SWAYSOCK XKB_DEFAULT_LAYOUT XKB_DEFAULT_VARIANT \
      DBUS_SESSION_BUS_ADDRESS
    exec ${pkgs.systemd}/bin/systemctl --user restart listener.service
  '';
in
lib.mkIf (sizeAtLeast "Min" && behavesAs.edge) {
  home.packages = [
    listener
    pkgs.fuzzel
    pkgs.wl-clipboard
  ];

  xdg.configFile."nexus/listener.datom".text = "{ ${placeName} }\n";

  systemd.user.services.listener = {
    Unit = {
      Description = "Listener Nexus and Translator";
      After = [
        "graphical-session.target"
        "pipewire.service"
        "pipewire-pulse.service"
      ];
      PartOf = [ "graphical-session.target" ];
    };

    Install.WantedBy = [ "graphical-session.target" ];

    Service = {
      ExecStart = "${pair}";
      Restart = "on-failure";
      RestartSec = 2;
      UMask = "0077";
      StandardError = "journal";
      PassEnvironment = [
        "DISPLAY"
        "WAYLAND_DISPLAY"
        "XDG_CURRENT_DESKTOP"
        "XDG_SESSION_TYPE"
        "XDG_RUNTIME_DIR"
        "NIRI_SOCKET"
        "DBUS_SESSION_BUS_ADDRESS"
      ];
    };
  };

  programs.niri.settings = {
    spawn-at-startup = [
      { command = [ "${startDictationServices}" ]; }
    ];

    binds."Mod+C" = {
      action = actions.spawn "${listener}/bin/listener" "Toggle";
      repeat = false;
      hotkey-overlay.title = "Listener Toggle";
    };

    binds."Mod+Ctrl+C" = {
      action = actions.spawn "${listener}/bin/listener" "Cancel";
      repeat = false;
      hotkey-overlay.title = "Listener Cancel";
    };
  };
}
