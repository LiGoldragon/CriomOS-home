{ inputs, pkgs, ... }:

let
  lib = pkgs.lib;
  minProfile = builtins.readFile ../../modules/home/profiles/min/default.nix;
  spawnAction = executable: argument: {
    command = [
      executable
      argument
    ];
  };
  niriModuleResult = import ../../modules/home/profiles/min/niri.nix {
    inherit inputs lib pkgs;
    config.lib.niri.actions.spawn = spawnAction;
    constants = inputs.criomos-lib.lib.constants;
    horizon.node.behavesAs.edge = true;
    user = {
      useFastRepeat = true;
      size = "Min";
    };
  };
  niriModule =
    if niriModuleResult ? content then niriModuleResult.content else niriModuleResult;
  terminalBinding = niriModule.programs.niri.settings.binds."Mod+Shift+Return".action.command;
  ghosttyHome =
    (inputs.home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      extraSpecialArgs = {
        inherit inputs;
        user = {
          size = "Min";
          useColemak = false;
          hasPublicKey = false;
          gitSigningKey = "";
          matrixId = "";
          isMultimediaDev = false;
          emailAddress = "ghostty-check@example.invalid";
          githubId = "ghostty-check";
          name = "ghostty-check";
          publicKeys = [ ];
        };
        horizon.node = {
          name = "ghostty-check";
          machine.architecture = "x86_64";
        };
        hexis = inputs.hexis.packages.${pkgs.stdenv.hostPlatform.system}.default;
        rustToolchain = pkgs.rustc;
      };
      modules = [
        ../../modules/home/core-packages.nix
        ../../modules/home/profiles/min/codex-next.nix
        ../../modules/home/profiles/min/default.nix
        {
          home = {
            username = "ghostty-check";
            homeDirectory = "/home/ghostty-check";
            stateVersion = "26.11";
          };
        }
      ];
    }).config;
  renderedGhosttyConfig = builtins.readFile ghosttyHome.xdg.configFile."ghostty/config".source;
in
assert pkgs.lib.assertMsg
  (pkgs.lib.hasInfix "dconf.settings.\"org/gnome/desktop/interface\".gtk-enable-primary-paste = true;" minProfile)
  "The minimum desktop profile must retain GTK primary-selection paste for Ghostty";
assert lib.assertMsg
  (terminalBinding == [ "${pkgs.ghostty}/bin/ghostty" "--gtk-single-instance=true" ])
  "Mod+Shift+Return must use Ghostty's GTK singleton, so its new window inherits the focused terminal working directory";
assert lib.assertMsg
  (ghosttyHome.programs.ghostty.settings.keybind == [ "ctrl+enter=unbind" ])
  "Ghostty must leave Ctrl+Enter unbound";
assert lib.assertMsg
  (renderedGhosttyConfig == "keybind = ctrl+enter=unbind\n")
  "Ghostty's rendered configuration must contain the exact Ctrl+Enter unbind";
pkgs.runCommand "ghostty-primary-selection" {
  terminalBinding = lib.concatStringsSep "\n" terminalBinding;
} ''
  test "$terminalBinding" = '${pkgs.ghostty}/bin/ghostty
--gtk-single-instance=true'
  grep -Fx 'keybind = ctrl+enter=unbind' ${ghosttyHome.xdg.configFile."ghostty/config".source}
  touch "$out"
''
