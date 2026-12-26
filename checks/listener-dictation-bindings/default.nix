{ inputs, pkgs, ... }:
let
  inherit (pkgs) lib;
  stateHome = "/state";
  profile =
    edge: size:
    import ../../modules/home/profiles/min/dictation.nix {
      inherit inputs lib pkgs;
      config.lib.niri.actions.spawn = executable: socket: request: {
        command = [
          executable
          socket
          request
        ];
      };
      config.programs.niri.settings.input.keyboard.xkb.layout = "us";
      config.xdg = { inherit stateHome; };
      horizon.node.behavesAs.edge = edge;
      user.size = size;
    };
  module = (profile true "Min").content;
  binds = module.programs.niri.settings.binds;
  units = module.systemd.user.services;
  translator = units.listener-translator;
  nexus = units.listener-nexus;
  listener = inputs.listener.packages.${pkgs.stdenv.hostPlatform.system}.default;
  client = "${listener}/bin/listener";
  bound = request: [
    client
    "${stateHome}/nexus/listener/translator"
    request
  ];
  files = lib.mapAttrsToList (path: file: ''
    ln -s ${file.source or (pkgs.writeText (baseNameOf path) file.text)} ${lib.escapeShellArg (baseNameOf path)}
  '') module.xdg.stateFile;
  assertion = lib.assertMsg;
in
assert assertion (
  (profile true "Min").condition
  && !(profile true "Zero").condition
  && !(profile false "Max").condition
) "Listener must keep the edge / minimum Home gate";
assert assertion (
  lib.mapAttrs (_: bind: bind.action.command) binds == {
    "Mod+C" = bound "Begin";
    "Mod+V" = bound "End";
    "Mod+Z" = bound "Cancel";
    "Mod+Alt+V" = bound "Recall";
  }
  && lib.all (binding: binding.repeat == false) (builtins.attrValues binds)
) "Listener must bind exactly its four keys without repeat";
assert assertion (
  lib.all (v: lib.elem v translator.Service.PassEnvironment) [
    "WAYLAND_DISPLAY"
    "XDG_RUNTIME_DIR"
    "NIRI_SOCKET"
    "DBUS_SESSION_BUS_ADDRESS"
  ]
) "The Translator's programs must have the session's environment";
assert assertion (lib.all (
  unit: unit.Unit.X-SwitchMethod == "keep-old" && unit.Service.UMask == "0077"
) [ translator nexus ]) "The Home planner must keep the running Listener on declaration changes";
# The two units' own commands, in a place of the check's own.
pkgs.runCommand "listener-dictation-bindings" { } ''
  umask 077
  mkdir -p place/audio
  cd place
  ${lib.concatStrings files}

  start() {
    ${translator.Service.ExecStartPre}
    ${translator.Service.ExecStart} 2>> log &
    translator=$!
    timeout 10 ${translator.Service.ExecStartPost}
    ${lib.concatStringsSep "\n    " nexus.Service.ExecStartPre}
    ${nexus.Service.ExecStart} 2>> log &
    nexus=$!
    until test -S nexus; do sleep 0.05; done
  }
  stop() {
    kill $translator $nexus
    wait $translator $nexus || true
  }
  say() { timeout 5 ${client} "$@"; }

  start
  test "$(say translator Jobs)" = 'JobsListed.[]'
  test "$(say translator End)" = Ended.Unchanged
  test "$(timeout 2 ${client} translator Levels)" = Level.Opened.0
  created="$(say translator-meta Configuration)"
  test "$created" != "''${created/realtime-gpt-transcribe/}"
  test "$(say translator-meta Configure.Delivery.Copied)" = Configured.Delivery.Copied
  stop

  # Another start keeps the store.
  start
  test "$(say translator-meta Configuration)" != "$created"
  test "$(say translator-meta Configure.Delivery.Pasted)" = Configured.Delivery.Pasted
  test "$(say translator-meta Configuration)" = "$created"
  stop
  touch "$out"
''
