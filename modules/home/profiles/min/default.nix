{
  lib,
  pkgs,
  criomos-lib,
  user,
  horizon,
  config,
  inputs,
  hexis,
  # Todo(data)
  ...
}:
let
  inherit (builtins) toJSON;
  inherit (lib)
    optionalAttrs
    optionalString
    optionals
    mkIf
    optional
    ;
  inherit (horizon) node;
  inherit (user)
    useColemak
    hasPublicKey
    gitSigningKey
    matrixId
    isMultimediaDev
    emailAddress
    ;
  inherit (user) githubId name;
  sizeAtLeast = (import ../../../../lib/horizon-user.nix { inherit lib; }).sizeAtLeast user.size;
  nodePublicKey = lib.findFirst (key: key.node == node.name) null user.publicKeys;
  codexSkillReadDeduplicationInstruction = "Skill-read de-duplication: A pasted <skill ...>...</skill> block is complete when it has matching opening and closing <skill> tags, a skill name, a location, and non-empty body text. Treat a complete pasted skill block as already loaded for this session. Read the same skill location again only when the block is structurally missing content, the user asks to verify source or freshness, or a higher-priority instruction explicitly requires verification.";

  codexPermissionDefaults = import ./codex-permission-defaults.nix;

  codexProjectTrust = trust_level: { inherit trust_level; };

  codexBuiltinAgent =
    {
      name,
      description,
      model,
      effort,
    }:
    ''
      name = ${toJSON name}
      description = ${toJSON description}
      developer_instructions = ${toJSON codexSkillReadDeduplicationInstruction}
      model = ${toJSON model}
      model_reasoning_effort = ${toJSON effort}
    '';

  codexBuiltinAgentFiles = {
    default = codexBuiltinAgent {
      name = "default";
      description = "Default Codex collaboration agent.";
      model = "gpt-5.6-luna";
      effort = "xhigh";
    };
    worker = codexBuiltinAgent {
      name = "worker";
      description = "Codex implementation collaboration agent.";
      model = "gpt-5.6-luna";
      effort = "high";
    };
    explorer = codexBuiltinAgent {
      name = "explorer";
      description = "Codex exploration collaboration agent.";
      model = "gpt-5.6-luna";
      effort = "xhigh";
    };
  };

  codexStatusLine = builtins.fromJSON (builtins.readFile ./codex-status-line.json);
  codexConfig = codexPermissionDefaults // {
    developer_instructions = codexSkillReadDeduplicationInstruction;
    model = (builtins.fromJSON (builtins.readFile ./codex-default-model.json)).id;
    model_reasoning_effort = "xhigh";
    personality = "pragmatic";
    plan_mode_reasoning_effort = "xhigh";

    features = {
      multi_agent = true;
      multi_agent_v2 = false;
    };

    projects = {
      "/home/li/git/CriomOS" = codexProjectTrust "trusted";
      "/home/li/git/TheBookOfSol" = codexProjectTrust "trusted";
      "/home/li" = codexProjectTrust "untrusted";
      "/home/li/git/Mentci-AI" = codexProjectTrust "trusted";
      "/home/li/git/Mentci-AI--dev" = codexProjectTrust "trusted";
      "/home/li/git/substack-mcp" = codexProjectTrust "trusted";
      "/home/li/git/pi-mentci" = codexProjectTrust "trusted";
      "/home/li/git/caraka-samhita" = codexProjectTrust "trusted";
      "/home/li/Criopolis" = codexProjectTrust "trusted";
      "/tmp" = codexProjectTrust "trusted";
      "/git/github.com/LiGoldragon/test-city" = codexProjectTrust "trusted";
      "/home/li/primary" = codexProjectTrust "trusted";
      "/home/li/git/CriomOS-home" = codexProjectTrust "trusted";
    };

    notice = {
      hide_rate_limit_model_nudge = true;
      model_migrations = {
        "gpt-5.1-codex-mini" = "gpt-5.3-codex";
        "gpt-5.2-codex" = "gpt-5.4";
        "gpt-5.3-codex" = "gpt-5.4";
      };
    };

    tui = codexStatusLine.tui // {
      theme = "github";
      status_line_use_colors = true;
    };

    plugins = {
      "gmail@openai-curated".enabled = true;
      "github@openai-curated".enabled = true;
    };

    agents = {
      default_subagent_model = "gpt-5.6-luna";
      default_subagent_reasoning_effort = "xhigh";
    };
  };

  homeDir = config.home.homeDirectory;

  fzfColemakBinds = import ./fzfColemak.nix;

  fzfBinds = (optionals useColemak fzfColemakBinds);

  mkFzfBinds = list: "--bind=" + (builtins.concatStringsSep "," list);

  fzfBindsString = optionalString (fzfBinds != [ ]) (mkFzfBinds fzfBinds);

  waylandQtpass = pkgs.qtpass.override { pass = waylandPass; };
  waylandPass = pkgs.pass.override {
    x11Support = false;
    waylandSupport = true;
  };

  fontPackages = with pkgs; [
    dejavu_fonts
    inter
    montserrat
    nerd-fonts.iosevka-term
    nerd-fonts.iosevka
    noto-fonts-color-emoji
  ];

  mkFcCache = pkgs.makeFontsCache { fontDirectories = fontPackages; };

  mkFontPaths = lib.concatMapStringsSep "\n" (path: "  <dir>${path}/share/fonts</dir>") fontPackages;

  mkFontConf = ''
    <?xml version='1.0'?>
    <!DOCTYPE fontconfig SYSTEM 'fonts.dtd'>
    <fontconfig>
    ${mkFontPaths}
      <cachedir>${mkFcCache}</cachedir>
    </fontconfig>
  '';

  pwvucontrolRoute = builtins.fromJSON (builtins.readFile ./pwvucontrol-route.json);
  pwvucontrol = inputs.self.legacyPackages.${pkgs.stdenv.hostPlatform.system}.${pwvucontrolRoute.command};
  pwvucontrolBin = lib.getExe' pwvucontrol pwvucontrolRoute.command;
  pwvucontrolDesktop = pkgs.runCommand pwvucontrolRoute.desktopFile { } ''
    substitute ${pwvucontrol}/share/applications/${pwvucontrolRoute.desktopFile} "$out" \
      --replace-fail ${lib.escapeShellArg "Exec=${pwvucontrolRoute.command}"} ${lib.escapeShellArg "Exec=${pwvucontrolBin}"}
  '';
  modernGraphicalPackages = with pkgs; [
    mpv
    # ctags
    swaylock
    grim
    slurp
    wayland-warpd
    zathura
    wl-clipboard
    libnotify
    imv
    # wf-recorder # Broken: accesses removed AVCodec fields (pix_fmts, ch_layouts, sample_fmts) incompatible with FFmpeg 9.0
    libva-utils
    ffmpeg-full
    # start("GTK")
    gitg
    pwvucontrol
    sonata
    dino
    # ptask # Broken
    transmission-remote-gtk
    # start("Qt")
    adwaita-qt
    qgnomeplatform
    waylandQtpass
    waylandPass
    crosspipe # Pipewire graph UI

    # TODO('horizon language')
    (pkgs.hunspell.withDicts (dicts: [
      dicts.en_GB-ize
      dicts.en_US
    ]))
    (aspellWithDicts (
      ds: with ds; [
        en
      ]
    ))

  ];

  brootConfig = toJSON { };

  wayland-warpd = pkgs.warpd.override { withX = false; };

  leta = pkgs.callPackage ../../../../packages/leta { };

  unixUtilities =
    with pkgs;
    [
      dua # Disk usage
      lsof # List open files
      delta # Git diff viewew
      cpulimit # Limit a process' CPU usage
      yggdrasil
      usbutils
      pciutils
      efivar # Hardware
      lshw
      gptfdisk
      parted # Disk utils
      wireguard-tools
    ]
    # Horizon projects `machine.architecture`, lowercase (`x86_64`,
    # `aarch64`): see horizon-rs `lib/src/model.rs` `Machine` and
    # `projection.rs` `architecture_name`. There is no `machine.arch`.
    ++ (optionals (node.machine.architecture == "x86_64") [ i7z ]);

  programmingTools = with pkgs; [
    # C
    stdenv.cc
    # Agent language intelligence
    leta
    typescript-language-server
    typescript
    gopls
    clang-tools
    ast-grep
    tree-sitter
    # Nix
    nil
    nixfmt
    npins
    # Clojure
    clojure
    babashka
    neil
    clj-kondo
    leiningen
    cljfmt
    # lisp
    zprint
    # Python
    python3
    ruff
    # Flashing
    avrdude
    # Shell
    shfmt
    # Other
    meld # GTK diff editor
    gg-jj # Jujutsu GUI
    lazyjj # # jujutsu TUI
    just
    difftastic
    tokei # Lines of code
    scc # Structured code counts
  ] ++ lib.optional
    (config.criomosHome.rustIteration.toolchain != null)
    config.criomosHome.rustIteration.toolchain;

  unixDeveloperPackages = unixUtilities ++ programmingTools;

  deploymentPackages = with pkgs; [
    age
    sops
    ssh-to-age
  ];

  claudeCodePackage = config.criomos.corePackages.claude;
  flowIdPackage = config.criomos.corePackages.flowId;

  mkRawRecoveryCommand =
    commandName: package: executableName:
    pkgs.writeShellApplication {
      name = commandName;
      text = ''
        unset CLAUDE_CODE_CHILD_SESSION CLAUDE_CODE_SESSION_KIND CLAUDE_CODE_SESSION_ID
        exec ${package}/bin/${executableName} --dangerously-skip-permissions "$@"
      '';
    };

  directClaude = mkRawRecoveryCommand "direct-claude" claudeCodePackage "claude";

  dolthubCreateDatabase = pkgs.callPackage ../../../../packages/dolthub-create-database { };

  hermes = inputs.hermes-agent.packages.${pkgs.stdenv.hostPlatform.system}.minimal.override {
    extraDependencyGroups = [ "anthropic" ];
  };
  hermesPolicy = builtins.fromJSON (builtins.readFile ./hermes-policy.json);
  hermesManaged = pkgs.writeTextDir "config.yaml" (builtins.toJSON hermesPolicy.settings);
  configuredHermes =
    if builtins.elem user.name hermesPolicy.accounts then
      pkgs.symlinkJoin {
        name = "hermes-agent-configured";
        paths = [ hermes ];
        nativeBuildInputs = [ pkgs.makeWrapper ];
        postBuild = ''
          wrapProgram "$out/bin/hermes" --set-default HERMES_MANAGED_DIR ${hermesManaged}
        '';
      }
    else
      hermes;

  AIPackages = [
    configuredHermes
    pkgs.gemini-cli
    # Cline, for the user; no Flow seat runs it.
    pkgs.cline
    (config.criomosHome.herdr.package or inputs.herdr.packages.${pkgs.stdenv.hostPlatform.system}.herdr)
    pkgs.orca-ide
    directClaude
    pkgs.llama-cpp
    (pkgs.callPackage ../../../../packages/gws { inherit inputs; })
    (pkgs.callPackage ../../../../packages/gws-account { inherit inputs; })
    (pkgs.callPackage ../../../../packages/playwright-cli { })
    (pkgs.callPackage ../../../../packages/plannotator { })
    flowIdPackage
  ];

  nixpkgsPackages =
    with pkgs;
    [
      mksh # saner bash
      retry
      ncpamixer
      flac
      shntool
      dvtm
      abduco # Multiplexer/session
      vis # regex Editor
      tree
      ncdu # File visualizing
      unzip
      unrar
      fuse
      cryptsetup
      # Network
      dolthubCreateDatabase
      sshfs-fuse
      ifmetric
      curl
      wget
      transmission_4
      tremc
      aria2 # multi-protocol download
      rsync
      nload
      nmap
      iftop
      # Wireless
      iw
      wirelesstools
      acpi
      sox # audio capture
      tio # serial tty
      androidenv.androidPkgs.platform-tools # adb/fastboot
      #== rust
      sd
      ripgrep
      fd
      eza
      bat
      broot
      eva # tui calculator
      # A delete the harness admits, where rm -f is refused (fem0): trash-put
      # moves a file or directory to the user's trash.
      trash-cli
    ]
    ++ modernGraphicalPackages # (Todo configure)
    ++ unixDeveloperPackages
    ++ (optionals isMultimediaDev (
      with pkgs;
      [
        inkscape
      ]
    ));

  nordvpnSeed = pkgs.writeScriptBin "nordvpn-seed" ''
    #!${pkgs.mksh}/bin/mksh
    GOPASS_PATH="nordaccount.com/API-Key"
    KEY_FILE="/etc/nordvpn/privateKey"
    API="https://api.nordvpn.com/v1/users/services/credentials"

    if [ $# -ge 1 ]; then
      TOKEN="$1"
    else
      TOKEN=$(${pkgs.gopass}/bin/gopass show -o "$GOPASS_PATH" 2>/dev/null)
      if [ -z "$TOKEN" ]; then
        print -u2 "no token at gopass path: $GOPASS_PATH"
        exit 1
      fi
    fi

    KEY=$(${pkgs.curl}/bin/curl -sf -u "token:''${TOKEN}" "$API" \
      | ${pkgs.jq}/bin/jq -r .nordlynx_private_key)

    if [ -z "$KEY" ] || [ "$KEY" = "null" ]; then
      print -u2 "failed to derive WireGuard private key from API"
      exit 1
    fi

    print "$KEY" > "$KEY_FILE"
    chmod 600 "$KEY_FILE"
    print "seeded $KEY_FILE"
  '';

  # nightshift + brightness shell wrappers retired — the chroma
  # daemon (modules/home/profiles/min/chroma.nix) now owns the
  # warmth and brightness axes. Kept until the daemon's
  # CLI / apply path was wired into the dispatcher; archive
  # incident `a415e3e` (zeus 2026-04-26, the systemd cycle that
  # the nightshift-sync chain produced) is what motivated the
  # consolidation.

in
{
  imports = [
    ./browser-control.nix
    ./codex-plain.nix
    ./codex-context-watch.nix
    ./default-opener.nix
    ./herdr.nix
    ./pi-models.nix
    ./rust-iteration.nix
  ];

  config = mkIf (sizeAtLeast "Min") {
    criomosHome.codexContextWatch = {
      # Held: these watchers act on running Codex threads and start only
      # on the living's word.
      enable = false;
      modelPolicies = {
        Astra = { effectiveContextWindow = 258400; refreshInputTokens = 163200; escalationInputTokens = 190400; };
        Luna = { effectiveContextWindow = 258400; refreshInputTokens = 163200; escalationInputTokens = 190400; };
        Sol = { effectiveContextWindow = 475000; refreshInputTokens = 300000; escalationInputTokens = 350000; };
        Terra = { effectiveContextWindow = 475000; refreshInputTokens = 300000; escalationInputTokens = 350000; };
      };
      additionalHomes = [
        "${homeDir}/.codex-next"
        "${homeDir}/.codex-next-5ck97j38j3sb"
        "${homeDir}/.codex-plain-i6q2ban20b4h"
      ];
      addresses = [
        "{ Field core Sol }"
        "{ Mind core Sol }"
        "{ Mind curriculum Sol }"
        "{ Mind dictateAndroid Sol }"
        "{ Mind flowNexus Sol }"
        "{ Mind harnessNexus Sol }"
        "{ Mind listener Sol }"
        "{ Mind lojix Sol }"
        "{ Mind makeshiftTools Sol }"
        "{ Mind messengerNexus Sol }"
        "{ Mind nixCriomos Sol }"
        "{ Mind research Sol }"
        "{ Mind subscription Sol }"
        "{ Mind versionZero Sol }"
        "{ Psyche core Astra }"
        "{ Psyche core Sol }"
        "{ Psyche research Sol }"
        "{ Psyche visualizer Sol }"
      ];
    };

    fonts.fontconfig = {
      enable = true;
      # TODO
      defaultFonts = {
        monospace = [ ];
        sansSerif = [ ];
        serif = [ ];
        emoji = [ ];
      };
    };

    # Ghostty 1.3 honors GTK's primary-selection preference.  Keep the
    # established Wayland middle-click/Shift+Insert paste behavior enabled.
    dconf.settings."org/gnome/desktop/interface".gtk-enable-primary-paste = true;

    services = {
      dunst = {
        enable = !(sizeAtLeast "Min");
        settings = {
          global = {
            geometry = "300x5-30+50";
            transparency = 10;
          };

          urgency_normal = {
            timeout = 10;
          };
        };
      };

      gpg-agent = {
        enable = true;
        enableZshIntegration = false;
        verbose = true;
        pinentry.package = pkgs.pinentry-gnome3;
        defaultCacheTtl = 10800;
        maxCacheTtl = 86400;
        defaultCacheTtlSsh = 3600;
        maxCacheTtlSsh = 86400;
        enableSshSupport = true;
        sshKeys = optional hasPublicKey nodePublicKey.keygrip;
      };

      mpd = {
        enable = true;
        musicDirectory = "~/Music";
        # Each user's daemon listens on a socket of its own: on a host with
        # several users, one shared 127.0.0.1:6600 lets only the first bind.
        network.listenAddress = "${config.services.mpd.dataDir}/socket";
      };

      pueue = {
        enable = true;
        settings = {
          shared = { };
          client = {
            dark_mode = config.stylix.polarity == "dark";
          };
          daemon = {
            default_parallel_tasks = 1;
          };
        };
      };

      # swaync disabled — noctalia handles notifications natively
      swaync.enable = false;
    };

    programs = {
      bat = {
        enable = true;
        config = {
          pager = "less -FR";
        };
      };

      # Fold in the previously hand-patched ~/.ssh/config entry for the
      # prometheus remote builder so it is declarative, not a local-only edit.
      # `prometheus` is a short alias for the reachable builder domain; the
      # keepalive settings hold the long-lived nix build/copy connections open.
      # (Host-specific for now; could be derived from the cluster's NixBuilder
      # node once a generic resolver exists.)
      ssh = {
        enable = true;
        matchBlocks."prometheus.goldragon.criome prometheus" = {
          hostname = "prometheus.goldragon.criome";
          serverAliveInterval = 20;
          serverAliveCountMax = 3;
        };
      };

      direnv = {
        enable = true;
        nix-direnv.enable = true;
      };

      ghostty = {
        enable = true;
        installVimSyntax = true;
        settings = {
          async-backend = "epoll";
          keybind = [ "ctrl+enter=unbind" ];
        };
      };

      fzf = {
        enable = true;
        defaultCommand = "fd --type f";
        defaultOptions = [ fzfBindsString ];
      };

      git = {
        enable = true;
        signing = mkIf hasPublicKey {
          key = gitSigningKey;
          signByDefault = true;
        };
        settings = {
          user.email = emailAddress;
          user.name = name;
          pull.rebase = true;
          init.defaultBranch = "main";
          github.user = githubId;
          ghq.root = "/git";
          hub.protocol = "ssh";
          # gas-city's bd-init script does `git config --global beads.role
          # maintainer` if unset. ~/.config/git/config is read-only (this
          # very file), so the write fails. Pre-set it declaratively so
          # the script's check passes without writing.
          beads.role = "maintainer";
        };
      };

      gpg = {
        enable = true;
        settings = { };
      };

      joshuto = {
        enable = true;
      };

      jujutsu = {
        enable = true;
        settings = {
          ui = {
            diff-instructions = false;
            diff-formatter = [
              "difft"
              "--color=always"
              "$left"
              "$right"
            ];
            # Editor fallback ABORTS instead of blocking on an interactive
            # editor. Every description-taking jj invocation must use
            # -m '<msg>' inline. Per psyche 2026-05-26 (intent record 808)
            # and skills/jj.md §"Descriptionless commits are forbidden".
            # Subagents repeatedly tripped on emacsclient blocking; the
            # /false/ shim exits non-zero so jj surfaces a clear failure
            # instead of waiting indefinitely.
            editor = "false";
          };
          user = {
            name = name;
            email = emailAddress;
          };
          signing = mkIf hasPublicKey {
            behavior = "own";
            backend = "gpg";
            key = gitSigningKey;
          };
        };
      };

      lapce = {
        enable = true;
        plugins = [ ];
        settings = {
          core = {
            modal = true;
            color-theme = if config.stylix.polarity == "dark" then "Lapce Dark" else "Lapce Light";
          };
          editor = {
            font-family = "Iosevka Nerd Font";
            font-size = 16;
            bracket-pair-colorization = true;
            highlight-matching-brackets = true;
          };
          ui = {
            open-editors-visible = false;
            font-size = 14;
          };
        };
      };

      bottom = {
        enable = true;
        settings = { };
      };

      starship = {
        enable = true;
      };

      zsh = {
        enable = true;
        dotDir = "${config.xdg.configHome}/zsh";
        history = {
          ignoreDups = true;
          expireDuplicatesFirst = true;
        };

        defaultKeymap = "viins";

        sessionVariables = {
          RSYNC_OLD_ARGS = 1;
          QT_QPA_PLATFORM = "wayland";
        };

        shellAliases = {
          tsync = "rsync --progress --recursive";
          nsync = "rsync --checksum --progress --recursive";
          dsync = "rsync --checksum --progress --recursive --delete";
        };

        initContent =
          builtins.readFile ../../nonNix/zshrc
          + ''
            if [[ $options[zle] = on ]]; then
            . ${pkgs.zsh-fzf-tab}/share/fzf-tab/fzf-tab.zsh
            fi
          ''
          + (optionalString useColemak (builtins.readFile ../../nonNix/colemak.zsh));
      };

      wofi = {
        enable = true;
      };

      zoxide.enable = true;
    };

    home = {
      sessionVariables = {
        CLAUDE_CODE_DISABLE_WORKFLOWS = "1";
        ENABLE_CLAUDEAI_MCP_SERVERS = "false";
      };

      packages =
        fontPackages
        ++ nixpkgsPackages
        ++ deploymentPackages
        ++ AIPackages
        ++ [
          nordvpnSeed
          pkgs.wl-gammarelay-rs
          # chroma daemon + CLI live in the chroma module
          # (modules/home/profiles/min/chroma.nix); it owns the
          # warmth + brightness paths now.
        ];

      file = {
        ".local/bin/${pwvucontrolRoute.command}".source = pwvucontrolBin;
        ".config/IJHack/QtPass.conf".text = ''
          [General]
          autoclearSeconds=20
          passwordLength=32
          useTrayIcon=false
          hideContent=false
          hidePassword=true
          clipBoardType=1
          hideOnClose=false
          passExecutable=${waylandPass}/bin/pass
          passTemplate=login\nurl
          pwgenExecutable=${pkgs.pwgen}/bin/pwgen
          startMinimized=false
          templateAllFields=false
          useAutoclear=true
          useTrayIcon=false
          version=${pkgs.qtpass.version}
        '';

        ".config/broot/conf.toml".text = brootConfig;

        ".codex/agents/default.toml".text = codexBuiltinAgentFiles.default;
        ".codex/agents/worker.toml".text = codexBuiltinAgentFiles.worker;
        ".codex/agents/explorer.toml".text = codexBuiltinAgentFiles.explorer;
      };

      activation.mergeCodexConfig = inputs.hexis.lib.mkManagedConfig {
        inherit lib pkgs hexis;
        file = "$HOME/.codex/config.toml";
        declared = codexConfig // optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
          mcp_servers.agent_browser = config.criomosHome.browserControl.stdio // {
            env_vars = config.criomosHome.browserControl.codexEnvironment;
          };
        };
        modes = codexStatusLine.modes // optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
          "/mcp_servers/agent_browser" = "always";
        } // {
          "/model" = "always";
          "/model_reasoning_effort" = "always";
          "/agents/default_subagent_model" = "always";
          "/agents/default_subagent_reasoning_effort" = "always";
          "/tui/model_availability_nux" = "always";
          "/tui/theme" = "once";
        };
      };
    };

    # programs.pi-mentci block dropped 2026-04-25 — pi-mentci itself
    # dropped from CriomOS-home flake.nix inputs.

    systemd = {
      user.services = {
        xdg-desktop-portal-gnome = {
          Unit = {
            Description = "Portal service (GNOME implementation)";
            PartOf = [ "graphical-session.target" ];
            After = [ "graphical-session.target" ];
          };
          Service = {
            ExecStart = "${pkgs.xdg-desktop-portal-gnome}/libexec/xdg-desktop-portal-gnome";
            Restart = "on-failure";
          };
          Install.WantedBy = [ "graphical-session.target" ];
        };

        wl-gammarelay-rs = {
          Unit = {
            Description = "DBus interface for display temperature, brightness and gamma control";
            PartOf = [ "graphical-session.target" ];
            # `graphical-session-pre.target` rather than `.target`:
            # avoids the cycle that the (now-retired) nightshift-sync
            # chain produced — see archive incident a415e3e
            # (2026-04-26 zeus). chroma-daemon is `After =
            # wl-gammarelay-rs.service`, which keeps the dependency
            # graph walking one direction only.
            After = [ "graphical-session-pre.target" ];
          };
          Service = {
            ExecStart = "${pkgs.wl-gammarelay-rs}/bin/wl-gammarelay-rs";
            Restart = "on-failure";
          };
          Install.WantedBy = [ "graphical-session.target" ];
        };

        # The three nightshift-* services and the brightness shell
        # were retired when chroma landed; the daemon owns those
        # paths now. See modules/home/profiles/min/chroma.nix.
      };
    };

    xdg = {
      dataFile."applications/${pwvucontrolRoute.desktopFile}".source = pwvucontrolDesktop;
      portal = {
        enable = true;
        extraPortals = with pkgs; [
          xdg-desktop-portal-gnome
          xdg-desktop-portal-gtk
        ];
        config.common = {
          default = [
            "gnome"
            "gtk"
          ];
          "org.freedesktop.impl.portal.FileChooser" = [ "gtk" ];
        };
      };

      configFile =
        builtins.mapAttrs (_: settings: { text = toJSON settings; }) (
          builtins.fromJSON (builtins.readFile ./wireplumber-rules.json)
        )
        // {
          "fontconfig/conf.d/10-CriomOS-fonts-paths.conf".text = mkFontConf;
          "handlr/handlr.toml".text = ''
            expand_wildcards = true
          '';
        };

      mimeApps = {
        enable = true;
        defaultApplications =
          let
            defaultMailer = "evolution.desktop";
            defaultAudioPlayer = "mpv.desktop";
          in
          {
            "audio/x-m4b" = defaultAudioPlayer;
            "application/zip" = "org.gnome.FileRoller.desktop";

            "x-scheme-handler/tg" = "org.telegram.desktop.desktop";
            "x-scheme-handler/tonsite" = "org.telegram.desktop.desktop";

            "application/epub+zip" = "calibre-ebook-viewer.desktop";
            "application/pdf" = "org.pwmt.zathura-pdf-mupdf.desktop";

            "x-scheme-handler/mailto" = defaultMailer;
            "x-scheme-handler/news" = defaultMailer;
            "x-scheme-handler/snews" = defaultMailer;
            "x-scheme-handler/nntp" = defaultMailer;
            "x-scheme-handler/feed" = defaultMailer;
            "message/rfc822" = defaultMailer;
            "application/rss+xml" = defaultMailer;
            "application/x-extension-rss" = defaultMailer;
          };
      };

    };
  };
}
