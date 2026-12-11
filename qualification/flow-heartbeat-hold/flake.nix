{
  description = "Qualification of the 0984 hold on the Flow heartbeat user units through Home activation, from the fallback to the candidate and back.";

  # Each side is a CriomOS revision, so that its Home Manager, sd-switch and
  # nixpkgs are exactly what that consumer resolves: CriomOS makes
  # criomos-home follow its own nixpkgs and home-manager. Override `fallback`,
  # `candidate` or `candidate/criomos-home` to qualify other revisions.
  inputs = {
    # The target tuple, which Lojix gives every CriomOS deploy.
    system.url = "path:./system";

    # The CriomOS live on Ouranos; it pins Home 2c467735.
    fallback.url = "github:LiGoldragon/CriomOS/fb5c50197c525223c99b35a2c2293caa5510d301";
    fallback.inputs.system.follows = "system";

    candidate.url = "github:LiGoldragon/CriomOS/ca3abab2a57dfa25ba49d51de76d436a4ae09cab";
    candidate.inputs.system.follows = "system";

    # CriomOS's own follows for criomos-home, restated. A command-line
    # `--override-input candidate/criomos-home ...` replaces that input with
    # CriomOS's follows dropped: Nix then resolves Home's own nixpkgs, Home
    # Manager and stub system instead. Restated here, they hold through such
    # an override; without one they are what CriomOS already resolves.
    candidate.inputs.criomos-home.inputs = {
      nixpkgs.follows = "candidate/nixpkgs";
      home-manager.follows = "candidate/home-manager";
      criomos-lib.follows = "candidate/criomos-lib";
      rust-overlay.follows = "candidate/rust-overlay";
      horizon.follows = "candidate/horizon";
      system.follows = "system";
      pkgs.follows = "candidate/pkgs";
      orchestrate.follows = "candidate/orchestrate";
      messenger-clj.follows = "candidate/messenger-clj";
      spirit.follows = "candidate/spirit";
    };
    fallback.inputs.criomos-home.inputs = {
      nixpkgs.follows = "fallback/nixpkgs";
      home-manager.follows = "fallback/home-manager";
      criomos-lib.follows = "fallback/criomos-lib";
      rust-overlay.follows = "fallback/rust-overlay";
      horizon.follows = "fallback/horizon";
      system.follows = "system";
      pkgs.follows = "fallback/pkgs";
      orchestrate.follows = "fallback/orchestrate";
      messenger-clj.follows = "fallback/messenger-clj";
      spirit.follows = "fallback/spirit";
    };
  };

  outputs =
    {
      system,
      fallback,
      candidate,
      ...
    }:
    let
      systemName = system.system;
      userName = "li";
      userId = 1001;
      home = "/home/${userName}";
      # What the real Home sets (flow-agent-stack.nix, place `main`).
      clientDirectory = "${home}/.local/state/nexus/main/current/bin";
      nexus = {
        inherit clientDirectory;
        configHome = "${home}/.config";
        journalIdentifier = "field-operator-heartbeat-main";
      };

      # The Home of one side, built as CriomOS builds Home: that side's
      # package set and Home Manager, and only that side's heartbeat module.
      sidePkgs = side: side.inputs.criomos-home.legacyPackages.${systemName};
      sideHome =
        side:
        side.inputs.home-manager.lib.homeManagerConfiguration {
          pkgs = sidePkgs side;
          extraSpecialArgs = {
            horizon.node.name = "ouranos";
            user.name = userName;
            user.githubId = "LiGoldragon";
          };
          modules = [
            "${side.inputs.criomos-home}/modules/home/profiles/min/flow-heartbeat.nix"
            (
              { lib, pkgs, ... }:
              {
                # Stub of the option the candidate's module reads.
                options.criomosHome.herdr.package = lib.mkOption {
                  type = lib.types.package;
                  default = pkgs.writeShellScriptBin "herdr" "exit 0";
                };
                # Stubs of what the candidate's reader text fills from the
                # rest of Home (flow-heartbeat.nix readerValues).
                options.criomosHome.fieldMonitoring.primaryRoot = lib.mkOption {
                  type = lib.types.str;
                  default = "${home}/primary";
                };
                options.criomosHome.builderCargo.tree = lib.mkOption {
                  type = lib.types.str;
                  default = "Code";
                };
                options.criomosHome.codexAppServers.flowSeatServer = lib.mkOption {
                  type = lib.types.attrs;
                  default = {
                    package = pkgs.writeShellScriptBin "codex" "exit 0";
                    socket = "${home}/.codex/app-server.sock";
                  };
                };
                config = {
                  programs.git.settings.ghq.root = "${home}/git";
                  home = {
                    username = userName;
                    homeDirectory = home;
                    # CriomOS userHomes.nix.
                    stateVersion = "26.05";
                  };
                  criomosHome.flowHeartbeat.nexus = nexus;
                };
              }
            )
          ];
        };
      fallbackHome = sideHome fallback;
      candidateHome = sideHome candidate;

      # The VM runs the fallback's system package set: the system on Ouranos.
      pkgs = sidePkgs fallback;

      # The hold: one drop-in per unit, in the highest-priority user directory.
      hold = pkgs.writeText "hold-0984.conf" ''
        [Unit]
        ConditionPathExists=!/
      '';

      # A Flow CLI that records its argv, one line per call, and exits with
      # the status in its status file (0 when absent).
      stubDirectory = "${home}/flow-stub";
      flowStub = pkgs.writeShellScript "flow" ''
        printf '%s\t%s\n' "$0" "$*" >> ${stubDirectory}/calls.log
        status=$(cat ${stubDirectory}/status 2>/dev/null || echo 0)
        exit "$status"
      '';

      # The stale, hand-left timer and its service, as `systemctl --user cat`
      # reads them on Ouranos; only the calendar is fast here (every 5 s, for
      # *-*-* *:09,29,49:00).
      fastCalendar = "*-*-* *:*:00/5";
      staleTimer = pkgs.writeText "field-operator-twenty-minute.timer" ''
        [Install]
        WantedBy=timers.target

        [Timer]
        AccuracySec=1s
        OnCalendar=${fastCalendar}
        Persistent=false
        Unit=field-operator-twenty-minute.service

        [Unit]
        Description=Ask the Field Operator for one beat every twenty minutes
      '';
      staleService = pkgs.writeText "field-operator-twenty-minute.service" ''
        [Service]
        ExecStart=%h/.local/bin/flow "Send.{ { Field operator Luna } MiddleAbrupt.Question.«Run one Operator beat: check every item of /home/li/primary/flows/operator-checklist.md, push on whatever has stopped, and answer this Question once, in one line, with a Flow Result that names this Question's id (MiddleAbrupt.Result.{ id text }, sent with flow Send), not only in your pane.» }"
        Restart=no
        Type=oneshot

        [Unit]
        Description=Send the periodic Operator beat Question to Field operator Luna
      '';

      # The compensator's timer and service, hand-placed; the service is harmless.
      compensatorTimer = pkgs.writeText "flow-refresh-compensator.timer" ''
        [Install]
        WantedBy=timers.target

        [Timer]
        AccuracySec=1s
        OnCalendar=${fastCalendar}
        Persistent=false
        Unit=flow-refresh-compensator.service

        [Unit]
        Description=Flow refresh compensator (fixture)
      '';
      compensatorLog = "${stubDirectory}/compensator.log";
      compensatorService = pkgs.writeText "flow-refresh-compensator.service" ''
        [Service]
        ExecStart=${pkgs.runtimeShell} -c "echo compensator-ran >> ${compensatorLog}"
        Type=oneshot

        [Unit]
        Description=Flow refresh compensator run (fixture)
      '';

      # What the Home Manager NixOS module generates for a user
      # (nixos/default.nix of the candidate's home-manager, startAsUserService
      # off, driver version 1): the activation runs from a login shell, which
      # imports the user session's variables when it has one.
      homeManagerSetupEnvironment = pkgs.writeScript "hm-setup-env" ''
        #! ${pkgs.runtimeShell} -el
        eval "$(
          XDG_RUNTIME_DIR=''${XDG_RUNTIME_DIR:-/run/user/$UID} systemctl --user show-environment 2> /dev/null \
          | ${pkgs.gnused}/bin/sed -En '/^(DBUS_SESSION_BUS_ADDRESS|DISPLAY|WAYLAND_DISPLAY|XAUTHORITY|XDG_RUNTIME_DIR)=/s/^/export /p'
        )"
        exec "$1/activate" --driver-version 1
      '';

      harnessUpdateLog = "/var/log/harness-update.log";
      harnessUpdateScript = generation: ''
        echo "$(date +%s) harness-update ran (${generation})" >> ${harnessUpdateLog}
      '';

      paths = {
        fallback_home = fallbackHome.activationPackage;
        candidate_home = candidateHome.activationPackage;
        hold = hold;
        flow_stub = flowStub;
        stale_timer = staleTimer;
        stale_service = staleService;
        compensator_timer = compensatorTimer;
        compensator_service = compensatorService;
      };
      preamble = ''
        USER = "${userName}"
        UID = ${toString userId}
        HOME = "${home}"
        CLIENT_DIRECTORY = "${clientDirectory}"
        STUB_DIRECTORY = "${stubDirectory}"
        FAST_CALENDAR = "${fastCalendar}"
        COMPENSATOR_LOG = "${compensatorLog}"
        HARNESS_UPDATE_LOG = "${harnessUpdateLog}"
      ''
      + builtins.concatStringsSep "" (
        builtins.attrValues (builtins.mapAttrs (name: path: "${pkgs.lib.toUpper name} = \"${path}\"\n") paths)
      );
    in
    {
      packages.${systemName} = {
        fallback-home = fallbackHome.activationPackage;
        candidate-home = candidateHome.activationPackage;
      };

      checks.${systemName}.flow-heartbeat-hold = pkgs.testers.runNixOSTest {
        name = "flow-heartbeat-hold";
        nodes.machine =
          { lib, ... }:
          {
            users.users.${userName} = {
              isNormalUser = true;
              uid = userId;
              linger = true;
            };
            # Registered in the VM's store, so activation can root them.
            virtualisation.additionalPaths = [
              fallbackHome.activationPackage
              candidateHome.activationPackage
            ];
            virtualisation.memorySize = 2048;
            # The writable store survives the reboot: the Nix database does, and
            # a tmpfs upper layer would lose the paths it lists.
            virtualisation.writableStoreUseTmpfs = false;

            # The system harness-update timer: Persistent, a fast calendar
            # (weekly on the real host), and a harmless oneshot.
            systemd.timers.harness-update = {
              description = "harness-update (fixture)";
              wantedBy = [ "timers.target" ];
              timerConfig = {
                OnCalendar = "*-*-* *:00/2:00";
                Persistent = true;
                AccuracySec = "1s";
                RandomizedDelaySec = 0;
              };
            };
            systemd.services.harness-update = {
              description = "harness-update run (fixture)";
              serviceConfig.Type = "oneshot";
              script = harnessUpdateScript "base";
            };

            # home-manager-li.service as the Home Manager NixOS module
            # generates it, with CriomOS's override (modules/nixos/userHomes.nix:
            # TimeoutStartSec 20min, PrivateTmp, RemainAfterExit false). The
            # base generation embeds the fallback Home.
            systemd.services.home-manager-li = {
              description = "Home Manager environment for ${userName}";
              stopIfChanged = false;
              wantedBy = [ "multi-user.target" ];
              wants = [ "nix-daemon.socket" ];
              after = [ "nix-daemon.socket" ];
              before = [ "systemd-user-sessions.service" ];
              unitConfig.RequiresMountsFor = home;
              environment = {
                QT_QPA_PLATFORM = "offscreen";
                HOME_MANAGER_BACKUP_EXT = "backup";
              };
              serviceConfig = {
                Type = "oneshot";
                RemainAfterExit = false;
                TimeoutStartSec = "20min";
                SyslogIdentifier = "hm-activate-${userName}";
                PrivateTmp = true;
                User = userName;
                ExecStart = "${homeManagerSetupEnvironment} ${fallbackHome.activationPackage}";
              };
            };

            # The second generation: fixture units differ, and the embedded
            # Home is the candidate's.
            specialisation.second.configuration = {
              systemd.services.home-manager-li.serviceConfig.ExecStart = lib.mkForce "${homeManagerSetupEnvironment} ${candidateHome.activationPackage}";
              systemd.services.harness-update.script = lib.mkForce (harnessUpdateScript "second");
              systemd.timers.harness-update.description = lib.mkForce "harness-update (fixture, second generation)";
              systemd.services.fixture-second = {
                description = "A unit only the second generation has";
                wantedBy = [ "multi-user.target" ];
                serviceConfig = {
                  Type = "oneshot";
                  RemainAfterExit = true;
                  ExecStart = "${pkgs.coreutils}/bin/true";
                };
              };
            };
          };
        testScript = preamble + builtins.readFile ./test.py;
      };
    };
}
