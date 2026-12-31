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
  clients = import ./listener-clients.nix { inherit inputs pkgs; };
  inherit (clients) placeName;
  listener = clients.package;
  matrixFile = "listener.matrix";
  wordsFile = "listener-v5-words.datom";
  settings = builtins.fromJSON (builtins.readFile ./listener-start.json);
  tools = "${pkgs.coreutils}/bin";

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
  pasteProgram = pkgs.writeShellScript "listener-paste-niri" ''
    export DOTOOL_XKB_LAYOUT=${lib.escapeShellArg config.programs.niri.settings.input.keyboard.xkb.layout}
    exec ${clients.packages.listener-paste}/bin/listener-paste ${lib.escapeShellArgs pasteArguments}
  '';
  copyProgram = "${pkgs.wl-clipboard}/bin/wl-copy";
  secretProgram = pkgs.writeShellScript "listener-read-secret" ''
    exec ${pkgs.gopass}/bin/gopass show -o "$1"
  '';

  initialConfiguration = ./listener-initial.datom;
  programs = pkgs.writeText "listener-programs.datom" ''
    { Some.{ ${pasteProgram} [] }
      Some.{ ${copyProgram} [] }
      Some.{ ${pkgs.libnotify}/bin/notify-send [ -a Listener -- ] }
      Some.{ ${secretProgram} [] } }
  '';

  datomString = import ../../../../lib/datom-string-shell.nix;
  pair = pkgs.writeShellScript "listener-start-pair" ''
    set -eu
    ${datomString}
    ${clients.place}
    ${tools}/mkdir -m 0700 -p -- "$LISTENER_PLACE/audio"
    cd "$LISTENER_PLACE"
    # A broken symlink is an existing entry, not permission to create.
    if [[ ! -e ${matrixFile} && ! -L ${matrixFile} ]]; then
      configuration=$(<${initialConfiguration})
      audio=$(datom_string "$LISTENER_PLACE/audio")
      printf '%s\n' "''${configuration//%AUDIO%/"$audio"}" > configuration.datom
      ${listener}/bin/listener-create
    fi

    words="''${XDG_CONFIG_HOME:-$HOME/.config}/nexus/${wordsFile}"
    ${tools}/ln -sfnT -- "$words" words.datom
    ${tools}/rm -f -- nexus nexus-meta translator translator-meta tuning

    stop_children() {
      for child in "''${nexus_pid:-}" "''${translator_pid:-}"; do
        [[ -n "$child" ]] || continue
        kill "$child" 2>/dev/null || true
      done
      wait || true
    }
    trap stop_children EXIT
    trap 'exit 0' TERM INT
    ${listener}/bin/listener-translator &
    translator_pid=$!
    for ((attempt=0; attempt<${toString settings.readinessAttempts}; attempt++)); do
      [[ ! -S tuning || ! -S translator || ! -S translator-meta ]] || break
      kill -0 "$translator_pid" 2>/dev/null || break
      ${tools}/sleep ${lib.escapeShellArg settings.readinessInterval}
    done
    ${tools}/timeout ${lib.escapeShellArg settings.tuningTimeout} \
      ${listener}/bin/listener ./tuning "$(<${programs})" >/dev/null

    # The Translator must be able to show a startup refusal before the
    # Nexus attempts to open the Matrix.
    ${listener}/bin/listener-nexus &
    nexus_pid=$!
    wait -n "$nexus_pid" "$translator_pid"
  '';

  # The old Matrix may still refer to the old programs until it is upgraded,
  # and the current Translator stores its tuning beside the Matrix.
  rootStorePaths = lib.escapeShellArgs [
    (import ../../../../lib/matrix-store-roots.nix { inherit lib pkgs; })
    "%S/nexus/${placeName}.store-roots"
    "%S/nexus/${placeName}/${matrixFile}"
    "%S/nexus/${placeName}/programs.signal"
    programs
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
    clients.ordinary
    clients.meta
    pkgs.fuzzel
    pkgs.wl-clipboard
  ];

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
      RestartSec = settings.restartSeconds;
      RestartPreventExitStatus = [ settings.truncatedStoreStatus ];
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
      action = actions.spawn "${clients.ordinary}/bin/listener" request;
      repeat = false;
      hotkey-overlay.title = "Listener ${request}";
    }) presentation.keys;
  };
}
