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
  placeName = "listener";
  matrixFile = "listener.matrix";
  wordsFile = "listener-words.datom";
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
      [
        "@PASTE@"
        "@COPY@"
        "@SECRET@"
      ]
      [
        (toString pasteProgram)
        copyProgram
        (toString secretProgram)
      ]
      (builtins.readFile ./listener-initial.datom)
  );

  datomString = import ../../../../lib/datom-string-shell.nix;
  nexus = pkgs.writeShellScript "listener-start-nexus" ''
    set -eu
    ${datomString}
    if [[ -e "$LISTENER_STATE_DIRECTORY/${matrixFile}" ]]; then
      exec ${listener}/bin/listener-nexus 'Open.${toString publicationCapacity}'
    fi
    configuration=$(<${initialConfiguration})
    audio=$(datom_string "$LISTENER_STATE_DIRECTORY/audio")
    live=$(datom_string "$LISTENER_STATE_DIRECTORY/live")
    configuration="''${configuration//%AUDIO%/"$audio"}"
    configuration="''${configuration//%LIVE%/"$live"}"
    exec ${listener}/bin/listener-nexus "Create.{ ${toString publicationCapacity} $configuration }"
  '';

  # Its words are read again for every notice, so they change while it runs.
  translator = pkgs.writeShellScript "listener-start-translator" ''
    exec ${listener}/bin/listener-translator "''${XDG_CONFIG_HOME:-$HOME/.config}/nexus/${wordsFile}"
  '';

  pair = pkgs.writeShellScript "listener-start-pair" ''
    set -eu
    ${datomString}
    export LISTENER_STATE_DIRECTORY="''${XDG_STATE_HOME:-$HOME/.local/state}/nexus/${placeName}"
    exec ${listener}/bin/listener-pair \
      "{ ${placeName} $(datom_string "$XDG_RUNTIME_DIR/nexus/${placeName}") $(datom_string "$LISTENER_STATE_DIRECTORY") }" \
      ${nexus} ${translator} ${lib.escapeShellArgs pairAdmission}
  '';

  # The Matrix outlives this Home generation, so the store paths it and its
  # initial configuration name (the paste, copy and secret programs) are
  # rooted beside it.
  rootStorePaths = lib.escapeShellArgs [
    (import ../../../../lib/matrix-store-roots.nix { inherit lib pkgs; })
    "%S/nexus/${placeName}.store-roots"
    "%S/nexus/${placeName}/${matrixFile}"
    initialConfiguration
  ];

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
  xdg.configFile."nexus/${wordsFile}".text =
    builtins.readFile "${inputs.listener}/crates/listener-emission/words.datom";

  systemd.user.services.listener = {
    Unit = {
      Description = "Listener Nexus and Translator";
      X-SwitchMethod = "keep-old";
      After = [
        "graphical-session.target"
        "pipewire.service"
        "pipewire-pulse.service"
      ];
      PartOf = [ "graphical-session.target" ];
    };

    Install.WantedBy = [ "graphical-session.target" ];

    Service = {
      ExecStartPre = rootStorePaths;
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

    binds = lib.mapAttrs (_: request: {
      action = actions.spawn "${listener}/bin/listener" request;
      repeat = false;
      hotkey-overlay.title = "Listener ${request}";
    }) presentation.keys;
  };
}
