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
  presentation = builtins.fromJSON (builtins.readFile ./listener-presentation.json);
  listenerPackages = inputs.listener.packages.${pkgs.stdenv.hostPlatform.system};
  listener = listenerPackages.default;
  # The place: one directory for the store, the sockets and the recordings,
  # where each program finds everything by its name (the listener README).
  inherit (presentation) place;
  socket = "${config.xdg.stateHome}/${place}/translator";

  pasteArguments = [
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

  # The four programs the Translator calls: paste, copy, notify and key.
  programs = ''
    { Some.{ ${pkgs.coreutils}/bin/env [ DOTOOL_XKB_LAYOUT=${config.programs.niri.settings.input.keyboard.xkb.layout}
        ${listenerPackages.listener-paste}/bin/listener-paste ${lib.concatStringsSep " " pasteArguments} ] }
      Some.{ ${pkgs.wl-clipboard}/bin/wl-copy [] }
      Some.{ ${pkgs.libnotify}/bin/notify-send [ -a Listener -- ] }
      Some.{ ${pkgs.gopass}/bin/gopass [ show -o ] } }
  '';

  # The Nexus hands its unfinished jobs over as it starts, so the Translator's
  # unit is started only when it listens and knows its programs.
  tune = pkgs.writeShellScript "listener-tune" ''
    until test -S translator; do ${pkgs.coreutils}/bin/sleep 0.05; done
    ${listener}/bin/listener tuning "$(${pkgs.coreutils}/bin/cat programs.datom)"
  '';

  # Where there is no store yet.
  create = pkgs.writeShellScript "listener-create-store" ''
    test -e listener.matrix || exec ${listener}/bin/listener-create
  '';

  unit = description: {
    Description = description;
    X-SwitchMethod = "keep-old";
    PartOf = [ "graphical-session.target" ];
  };
  service = binary: {
    Type = "exec";
    UMask = "0077";
    StateDirectory = "${place} ${place}/audio";
    StateDirectoryMode = "0700";
    WorkingDirectory = "%S/${place}";
    ExecStart = "${listener}/bin/${binary}";
    Restart = "on-failure";
    RestartSec = 2;
  };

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
    exec ${pkgs.systemd}/bin/systemctl --user restart listener-translator.service listener-nexus.service
  '';
in
lib.mkIf (sizeAtLeast "Min" && behavesAs.edge) {
  home.packages = [
    listener
    pkgs.fuzzel
    pkgs.wl-clipboard
  ];

  xdg.stateFile = {
    "${place}/configuration.datom".source = ./listener-initial.datom;
    "${place}/programs.datom".text = programs;
    # Its words are read again for every notice, so they change while it runs.
    "${place}/words.datom".source = "${inputs.listener}/crates/listener-emission/words.datom";
  };

  systemd.user.services.listener-translator = {
    Unit = unit "The translator of the Listener" // {
      After = [ "graphical-session.target" ];
    };
    Install.WantedBy = [ "graphical-session.target" ];
    Service = service "listener-translator" // {
      ExecStartPre = "${pkgs.coreutils}/bin/rm -f translator translator-meta tuning";
      ExecStartPost = "${tune}";
      TimeoutStartSec = 10;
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

  systemd.user.services.listener-nexus = {
    Unit = unit "The Listener" // {
      Wants = [ "listener-translator.service" ];
      After = [
        "graphical-session.target"
        "pipewire.service"
        "pipewire-pulse.service"
        "listener-translator.service"
      ];
    };
    Install.WantedBy = [ "graphical-session.target" ];
    Service = service "listener-nexus" // {
      ExecStartPre = [
        "${pkgs.coreutils}/bin/rm -f nexus nexus-meta"
        "${create}"
      ];
    };
  };

  programs.niri.settings = {
    spawn-at-startup = [
      { command = [ "${startDictationServices}" ]; }
    ];

    binds = lib.mapAttrs (_: request: {
      action = actions.spawn "${listener}/bin/listener" socket request;
      repeat = false;
      hotkey-overlay.title = "Listener ${request}";
    }) presentation.keys;
  };
}
