{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.criomosHome.herdr;
  herdrPackage = pkgs.callPackage ../../../../packages/herdr { inherit inputs; };
  stableCodexPackage = config.criomos.corePackages.codex;
  stableCodexClientPackage = pkgs.writeShellApplication {
    name = "codex-stable-flow-client";
    text = ''
      export CODEX_HOME=${lib.escapeShellArg "${config.home.homeDirectory}/.codex-next"}
      exec ${stableCodexPackage}/bin/codex "$@"
    '';
  };
  # Keep independent Herdr/module evaluations total; the complete Home
  # profile supplies the Flow seat's client (codex-current.nix).
  nextCodexClientExecutable =
    config.criomosHome.codexAppServers.flowSeatServer.clientExecutable
      or "${config.criomos.corePackages.codex}/bin/codex-next-flow-client";
  # Keep the hook byte-for-byte with the pinned Herdr integration that owns
  # its protocol. The Flow next client sets CODEX_HOME=.codex-next, so the
  # ordinary .codex installation is deliberately not reused for this seat.
  codexNextHook = builtins.readFile "${inputs.herdr}/src/integration/assets/codex/herdr-agent-state.sh";
  herdrConfig = pkgs.writeText "herdr-config.toml" (
    lib.optionalString (cfg.onboarding != null) "onboarding = ${lib.boolToString cfg.onboarding}\n"
    + ''
    [agents]
    codex_executables = [
      "${stableCodexClientPackage}/bin/codex-stable-flow-client",
      "${nextCodexClientExecutable}",
      ${lib.optionalString (config.criomosHome.codexPlain.enable or false) ''"${config.criomosHome.codexPlain.clientPackage}/bin/codex-plain-flow-client",''}
      ${lib.concatMapStringsSep "\n  " (executable: ''"${executable}",'') cfg.extraCodexExecutables}
    ]

    [theme]
    auto_switch = true
    dark_name = "catppuccin"
    light_name = "catppuccin-latte"

    [ui.toast]
    delivery = "terminal"

    [ui.sound]
    enabled = false

    [ui]
    agent_panel_sort = "spaces"
    ''
  );
in
{
  imports = [ ./herdr-pane-zsh.nix ];

  options.criomosHome.herdr = {
    package = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = herdrPackage;
      description = "Pinned Herdr package with the CriomOS exact Codex executable boundary.";
    };
    stableCodexClientPackage = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = stableCodexClientPackage;
      description = "Immutable Flow client wrapper that sets only stable CODEX_HOME and forwards argv unchanged.";
    };
    extraCodexExecutables = lib.mkOption {
      type = lib.types.listOf (lib.types.strMatching "/.+");
      default = [ ];
      description = "Further exact Codex executables the shared configuration (herdr/config.toml) accepts, after the stable, next and plain Flow clients: those of a session that runs at the user's own configuration root.";
    };
    onboarding = lib.mkOption {
      type = lib.types.nullOr lib.types.bool;
      default = null;
      description = "The default Herdr's onboarding setting; null leaves it to Herdr.";
    };
  };

  config = {
    xdg.configFile."herdr/config.toml".source = herdrConfig;

    home.file.".codex-next/herdr-agent-state.sh" = {
      text = codexNextHook;
      executable = true;
    };

    # Hexis owns only the feature which makes Codex consume hooks; every other
    # key in this separate next-client configuration remains user state.
    home.activation.mergeCodexNextHerdrFeature = inputs.hexis.lib.mkManagedConfig {
      inherit lib pkgs;
      hexis = inputs.hexis.packages.${pkgs.stdenv.hostPlatform.system}.default;
      file = "$HOME/.codex-next/config.toml";
      declared.features.hooks = true;
      modes."/features/hooks" = "always";
    };

    # Herdr's supported installer preserves foreign hook groups.  Do the same
    # declaratively: replace only the Herdr next-home hook, retaining every other
    # SessionStart command and all other events.  This hooks file belongs to one
    # CODEX_HOME, so a Herdr hook naming any .codex-next home is ours: the one
    # under $HOME is the declared entry, one under another home is a stale copy
    # carried in by a moved home and would report agent state twice.
    home.activation.mergeCodexNextHerdrSessionHook = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      hooks_path="$HOME/.codex-next/hooks.json"
      hook_path="$HOME/.codex-next/herdr-agent-state.sh"
      mkdir -p "$HOME/.codex-next"
      if [ -e "$hooks_path" ] && [ ! -f "$hooks_path" ]; then
        echo "Refusing Herdr Codex hook merge: $hooks_path is not a regular file" >&2
        exit 1
      fi
      temporary_hooks="$(${pkgs.coreutils}/bin/mktemp "$hooks_path.XXXXXX")"
      trap '${pkgs.coreutils}/bin/rm -f "$temporary_hooks"' EXIT
      if [ -e "$hooks_path" ]; then
        ${pkgs.jq}/bin/jq --arg hook "$hook_path" '
          def ours:
            (.type == "command")
            and ((.command // "") | type == "string" and contains("/.codex-next/herdr-agent-state.sh"));
          if type != "object" then error("Codex hooks root must be an object") else . end
          | .hooks = (.hooks // {})
          | if (.hooks | type) != "object" then error("Codex hooks must be an object") else . end
          | .hooks.SessionStart = (
              (.hooks.SessionStart // [])
              | if type != "array" then error("Codex SessionStart hooks must be an array") else . end
              | [ .[]
                  | if (.hooks | type?) == "array" then
                      .hooks |= map(select(ours | not))
                    else . end
                  | select((.hooks | type?) != "array" or (.hooks | length) > 0)
                ]
              + [{ hooks: [{ type: "command", command: ("bash " + ($hook | @sh) + " session"), timeout: 10 }] }]
            )
        ' "$hooks_path" > "$temporary_hooks"
      else
        ${pkgs.jq}/bin/jq -n --arg hook "$hook_path" \
          '{ hooks: { SessionStart: [{ hooks: [{ type: "command", command: ("bash " + ($hook | @sh) + " session"), timeout: 10 }] }] } }' \
          > "$temporary_hooks"
      fi
      ${pkgs.coreutils}/bin/mv "$temporary_hooks" "$hooks_path"
      trap - EXIT
    '';
  };
}
