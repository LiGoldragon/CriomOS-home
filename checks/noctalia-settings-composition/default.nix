{ pkgs, inputs, ... }:
let
  system = pkgs.stdenv.hostPlatform.system;
  hexisPackage = inputs.hexis.packages.${system}.default;
  homeOf = username: inputs.home-manager.lib.homeManagerConfiguration {
    inherit pkgs;
    extraSpecialArgs = {
      inherit inputs;
      hexis = hexisPackage;
      horizon.node.behavesAs.edge = true;
    };
    modules = [
      inputs.stylix.homeModules.stylix
      inputs.niri-flake.homeModules.config
      inputs.noctalia.homeModules.default
      # As in homeModules.default: noctalia's module declares programs.noctalia,
      # and a Home Manager that declares it too has its own left out.
      { disabledModules = [ "programs/noctalia" ]; }
      ../../modules/home/profiles/min/sfwbar.nix
      ../../modules/home/returned.nix
      { criomos.returned.told = [ "example.service" ]; }
      {
        home = {
          inherit username;
          homeDirectory = "/home/${username}";
          stateVersion = "26.11";
        };

        # Exercise the actual upstream dark-mode definition that caused the
        # activation build conflict, rather than a hand-written approximation.
        stylix = {
          enable = true;
          polarity = "dark";
          base16Scheme = ../../modules/home/ignis.yaml;
        };

        programs.noctalia.validateConfig = false;
        programs.niri.package = pkgs.lib.mkForce pkgs.niri;
      }
    ];
  };
  accountNames = [ "noctalia-check" "noctalia-second-guest" ];
  homeConfiguration = homeOf (builtins.head accountNames);
  reconcileOf = username:
    pkgs.writeShellScript "reconcile-noctalia-settings-${username}"
      (homeOf username).config.home.activation.reconcileNoctaliaSettings.data;
  settings = homeConfiguration.config.programs.noctalia.settings;
  configToml =
    builtins.readFile
      homeConfiguration.config.xdg.configFile."noctalia/config.toml".source;
  parsedConfigToml = builtins.fromTOML (builtins.unsafeDiscardStringContext configToml);
  returned = homeConfiguration.config.criomos.returned;
  settingsTellingNobody =
    (homeConfiguration.extendModules {
      modules = [ { criomos.returned.told = pkgs.lib.mkForce [ ]; } ];
    }).config.programs.noctalia.settings;
  noctaliaShell = homeConfiguration.config.programs.noctalia.package;
  noctaliaExecutable = pkgs.lib.getExe' noctaliaShell "noctalia";
  generatedConfig = pkgs.writeText "noctalia-settings-composition.toml" configToml;
in
assert pkgs.lib.assertMsg (
  builtins.all (username: (homeOf username).config.programs.noctalia.settings.lockscreen.show_session_buttons == false)
    accountNames
  && parsedConfigToml.lockscreen.show_session_buttons == false
  && !(parsedConfigToml ? lockscreen_widgets)
) "every Home must declare the global lock-screen policy without naming an output";
assert pkgs.lib.assertMsg (
  settings.theme.mode == "external"
) "Noctalia must consume Chroma's external light/dark mode";
assert pkgs.lib.assertMsg (
  settings.theme.source == "wallpaper"
) "the declared Noctalia theme source must override Stylix's custom-palette target";
assert pkgs.lib.assertMsg (
  settings.theme.wallpaper_scheme == "m3-rainbow"
) "the declared Noctalia wallpaper scheme must remain effective";
assert pkgs.lib.assertMsg (
  settings.bar.main.margin_ends == 0
) "the Noctalia bar must remain configured for full output width";
assert pkgs.lib.assertMsg (
  settings.bar.main.start == [
    "launcher"
    "clock"
    "media"
  ]
  && settings.bar.main.center == [ "workspaces" ]
  &&
    settings.bar.main.end == [
      "listener-level"
      "tray"
      "battery"
      "volume"
      "brightness"
      "control-center"
    ]
  && settings.widget.listener-level.type == "criomos/listener-level:level"
  && settings.widget.tray.drawer
  && settings.widget.battery.display_mode == "graphic"
) "the Noctalia bar must retain its complete v5 lane order and listener plugin alias";
assert pkgs.lib.assertMsg (
  !(settings.bar ? widgets)
  && !(settings.bar.main ? left)
  && !(settings.bar.main ? right)
  && !(settings.bar.main ? startWidgets)
  && !(settings.bar.main ? endWidgets)
) "the Noctalia bar must not retain v4 lane fields";
assert pkgs.lib.assertMsg (builtins.all builtins.isString (
  settings.bar.main.start ++ settings.bar.main.center ++ settings.bar.main.end
)) "every Noctalia v5 bar lane entry must be a string";
assert pkgs.lib.assertMsg (
  !(builtins.elem "solar-time" settings.bar.main.start)
  && !(builtins.elem "active-network" settings.bar.main.end)
  && !(builtins.elem "plugin:solar-time" settings.bar.main.start)
  && !(builtins.elem "plugin:active-network" settings.bar.main.end)
) "unregistered v4 plugin entries must not remain in v5 bar lanes";
assert pkgs.lib.assertMsg (
  parsedConfigToml.idle.pre_action_fade_seconds == 5
  &&
    parsedConfigToml.idle.behavior."screen-off" == {
      enabled = true;
      timeout = 300;
      action = "command";
      command = "${homeConfiguration.config.programs.niri.package}/bin/niri msg action power-off-monitors";
      resume_command = returned.touched;
    }
  &&
    parsedConfigToml.idle.behavior.lock == {
      enabled = true;
      timeout = 3600;
      action = "lock";
    }
) "the generated Noctalia TOML must declare the v5 screen-off and lock behaviors";
assert pkgs.lib.assertMsg (
  parsedConfigToml.hooks == { session_unlocked = returned.unlocked; }
  && !(settingsTellingNobody ? hooks.session_unlocked)
  && !(settingsTellingNobody.idle.behavior."screen-off" ? resume_command)
) "Noctalia must tell of his return, by the first touch and by the unlocking, where a unit is told";
assert pkgs.lib.assertMsg (
  !(parsedConfigToml.idle ? enabled)
  && !(parsedConfigToml.idle ? fadeDuration)
  && !(parsedConfigToml.idle ? lockTimeout)
  && !(parsedConfigToml.idle ? screenOffTimeout)
  && !(parsedConfigToml.idle ? suspendTimeout)
) "the generated Noctalia TOML must not retain ignored v4 idle settings";
pkgs.runCommand "noctalia-settings-composition" { nativeBuildInputs = [ noctaliaShell ]; } ''
    state_home="$TMPDIR/noctalia-state-home"
    state_file="$state_home/.local/state/noctalia/settings.toml"
    mkdir -p "$(dirname "$state_file")"
    cat >"$TMPDIR/existing-outputs.toml" <<'EOF'
  [theme]
  mode = "auto"

  [plugins]
  enabled = ["criomos/listener-level"]

  [preserved]
  value = "user-state"

  [lockscreen]
  show_session_buttons = true
  fingerprint = true

  [lockscreen_widgets.widget."lockscreen-login-box@eDP-1"]
  type = "login_box"

  [lockscreen_widgets.widget."lockscreen-login-box@eDP-1".settings]
  show_session_buttons = true
  show_weather = true

  [lockscreen_widgets.widget."lockscreen-login-box@HDMI-A-2"]
  type = "login_box"

  [lockscreen_widgets.widget."lockscreen-login-box@HDMI-A-2".settings]
  show_session_buttons = true
  show_media = false
  EOF
    printf '[preserved]\nvalue = "user-state"\n' >"$TMPDIR/no-outputs.toml"
    export HOME="$state_home"
    export DRY_RUN_CMD=
    export VERBOSE_ARG=

    ${pkgs.lib.concatMapStringsSep "\n" (username: ''
      for before in "$TMPDIR"/{existing-outputs,no-outputs}.toml; do
        cp "$before" "$state_file"
        ${reconcileOf username}
        ${pkgs.python3}/bin/python - "$before" "$state_file" <<'PY'
      import pathlib
      import sys
      import tomllib

      before, after = (tomllib.loads(pathlib.Path(path).read_text()) for path in sys.argv[1:3])
      assert after["lockscreen"] == before.get("lockscreen", {}) | {"show_session_buttons": False}
      assert after.get("lockscreen_widgets") == before.get("lockscreen_widgets")
      assert after["theme"]["mode"] == "external"
      assert after["plugins"]["enabled"] == [
          "criomos/listener-level",
          "criomos/solar-time",
          "criomos/active-network",
      ]
      assert after["preserved"] == before["preserved"]
      PY
      done
    '') accountNames}

    validation_output="$TMPDIR/noctalia-config-validation"
    ${noctaliaExecutable} config validate ${generatedConfig} >"$validation_output" 2>&1
    ${pkgs.coreutils}/bin/cat "$validation_output"
    if ${pkgs.gnugrep}/bin/grep -E ':[[:space:]](idle\.|bar\.(widgets|main)\.|widget\.|lockscreen\.)[^:]*:[[:space:]]unknown setting' "$validation_output"; then
      echo 'Noctalia validator reported an unrecognized managed setting' >&2
      exit 1
    fi
    touch "$out"
''
