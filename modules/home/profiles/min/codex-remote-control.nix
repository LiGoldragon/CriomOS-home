{
  config,
  inputs,
  lib,
  pkgs,
  horizon,
  user,
  hexis,
  ...
}:
let
  sizeAtLeast = (import ../../../../lib/horizon-user.nix { inherit lib; }).sizeAtLeast user.size;
  primaryWorkspace = "${config.home.homeDirectory}/primary";
  primaryWorkspacePointer = lib.replaceStrings [ "~" "/" ] [ "~0" "~1" ] primaryWorkspace;
  mediumEnabled = sizeAtLeast "Medium";
  edgeEnabled = ((horizon.node.behavesAs or { }).edge or false);
  desktopEnabled = edgeEnabled && mediumEnabled;
  claudeCodePackage = config.criomos.corePackages.claude;
  claudeCodeRetention = import ../../../../packages/claude-code-retention {
    inherit pkgs inputs;
  };
  claudePermissionRequestHook =
    pkgs.callPackage ../../../../owned-agents/claude-code/permission-request-hook.nix
      { };
  waylandArgs = "--ozone-platform=wayland";
  claudeDesktopPackage = pkgs.callPackage ../../../../owned-agents/claude-desktop { };
  claudeDesktopEntry = pkgs.runCommand "claude-desktop.desktop" { } ''
    substitute "${claudeDesktopPackage}/share/applications/claude-desktop.desktop" "$out" \
      --replace-fail 'Exec=claude-desktop ' 'Exec=${lib.getExe claudeDesktopPackage} '
  '';
  chatgpt = pkgs.callPackage ../../../../owned-agents/chatgpt {
    commandLineArgs = waylandArgs;
  };
  chatgptDesktopEntry = pkgs.runCommand "chatgpt.desktop" { } ''
    substitute "${chatgpt}/share/applications/chatgpt.desktop" "$out" \
      --replace-fail 'Exec=chatgpt ' 'Exec=${lib.getExe chatgpt} '
  '';
  obsidianPkgs = import inputs.nixpkgs {
    inherit (pkgs.stdenv.hostPlatform) system;
    config = {
      allowUnfree = false;
      allowUnfreePredicate = package: lib.getName package == "obsidian";
    };
  };
  obsidian = obsidianPkgs.obsidian.override {
    commandLineArgs = waylandArgs;
  };
in
{
  imports = [ ./browser-control.nix ];
  config = lib.mkMerge [
    {
      home.sessionVariables = lib.mkIf (user.capabilities != [ ]) {
        CLAUDE_CODE_ARTIFACT_AUTO_OPEN = "0";
      };

      home.packages = [
        claudeCodePackage
        config.criomos.corePackages.codexLaunch
      ];

      home.activation.claudeCodeRetention = lib.mkIf (lib.elem user.name claudeCodeRetention.accounts) (
        lib.hm.dag.entryAfter [ "writeBoundary" ] ''
          run ${lib.getExe claudeCodeRetention}
        ''
      );

      # Bypass still asks a human when Claude Code's own safety checks stop a
      # command.  The PermissionRequest hook allows it and logs every request
      # to ~/.local/state/claude/permission-requests.jsonl.  Only this
      # hook event is asserted; Herdr's SessionStart hook and other events stay
      # user state.
      home.activation.mergeClaudePermissionDefaults = inputs.hexis.lib.mkManagedConfig {
        inherit lib pkgs hexis;
        file = "$HOME/.claude/settings.json";
        declared = {
          permissions.defaultMode = "bypassPermissions";
          hooks.PermissionRequest = [
            {
              matcher = "Bash";
              hooks = [
                {
                  type = "command";
                  command = "${claudePermissionRequestHook}/bin/claude-permission-request-hook";
                }
              ];
            }
          ];
        }
        // lib.optionalAttrs (user.capabilities != [ ]) {
          env.CLAUDE_CODE_ARTIFACT_AUTO_OPEN = "0";
        };
        modes = {
          "/permissions/defaultMode" = "always";
          "/hooks/PermissionRequest" = "always";
        }
        // lib.optionalAttrs (user.capabilities != [ ]) {
          "/env/CLAUDE_CODE_ARTIFACT_AUTO_OPEN" = "always";
        };
      };

      home.activation.canonicalizeClaudeWorkspaceTrust =
        lib.hm.dag.entryBefore [ "mergeClaudeWorkspaceTrust" ]
          ''
            claude_config="$HOME/.claude.json"
            workspace=${lib.escapeShellArg primaryWorkspace}
            if [ -f "$claude_config" ]; then
              if ${pkgs.jq}/bin/jq -e --arg workspace "$workspace" '
                (.projects | type) == "object"
                and .projects[$workspace] != null
                and (.projects[$workspace] | type) != "object"
              ' "$claude_config" >/dev/null; then
                temporary_config="$(${pkgs.coreutils}/bin/mktemp "$claude_config.XXXXXX")"
                ${pkgs.jq}/bin/jq --arg workspace "$workspace" \
                  '.projects[$workspace] = { hasTrustDialogAccepted: true }' \
                  "$claude_config" > "$temporary_config"
                ${pkgs.coreutils}/bin/chmod --reference="$claude_config" "$temporary_config"
                ${pkgs.coreutils}/bin/mv "$temporary_config" "$claude_config"
              fi
            fi
          '';

      home.activation.mergeClaudeWorkspaceTrust = inputs.hexis.lib.mkManagedConfig {
        inherit lib pkgs hexis;
        file = "$HOME/.claude.json";
        declared = {
          projects.${primaryWorkspace}.hasTrustDialogAccepted = true;
        }
        // lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
          mcpServers.agent_browser = config.criomosHome.browserControl.stdio // {
            type = "stdio";
          };
        };
        modes = {
          "/projects/${primaryWorkspacePointer}/hasTrustDialogAccepted" = "always";
        }
        // lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
          "/mcpServers/agent_browser" = "always";
        };
      };
    }
    (lib.mkIf desktopEnabled {
      home.packages = [
        claudeDesktopPackage
        chatgpt
        obsidian
      ];

      # A running launcher can still hold the bare command from the system
      # entry. Keep that command on the Home package until the system carries it.
      home.file.".local/bin/claude-desktop".source = lib.getExe claudeDesktopPackage;
      xdg.dataFile."applications/claude-desktop.desktop".source = claudeDesktopEntry;
      # Noctalia watches the XDG application directory and also checks its
      # mtime on open. Invalidate it after linking the whole generation.
      home.activation.refreshDesktopApplications = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
        run ${lib.getExe' pkgs.coreutils "touch"} -cm -- ${lib.escapeShellArg "${config.xdg.dataHome}/applications"}
      '';
      xdg.mimeApps.defaultApplications."x-scheme-handler/claude" = "claude-desktop.desktop";
      # Cover the still-cached bare entry until the system has this package.
      home.file.".local/bin/chatgpt".source = lib.getExe chatgpt;
      xdg.dataFile."applications/chatgpt.desktop".source = chatgptDesktopEntry;
      xdg.mimeApps.defaultApplications."x-scheme-handler/codex" = "chatgpt.desktop";
    })
  ];
}
