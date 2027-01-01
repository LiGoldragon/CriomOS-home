{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.criomosHome.endedArchive;
  home = config.home.homeDirectory;
  current = config.criomosHome.flowCurrent;
  program = pkgs.runCommand "flow-ended-archive" { } ''
    install -Dm644 ${./ended-archive/sweep.py} "$out/sweep.py"
    install -Dm644 ${../../../../lib/flow-threads.py} "$out/flow_threads.py"
  '';
  configPath = "ended-archive/config.json";
  settings = pkgs.writeText "ended-archive.json" (builtins.toJSON cfg.settings);
  unitDir = "${config.xdg.configHome}/systemd/user";
in
{
  options.criomosHome.endedArchive = {
    enable = lib.mkEnableOption "the Claude ended-account-row sweep for the local Flow";
    flowUnit = lib.mkOption {
      type = lib.types.str;
      description = "The local Flow service whose journal witnesses completed Claude launches.";
    };
    carrierDirectory = lib.mkOption {
      type = lib.types.str;
      description = "An existing Claude working directory whose workspace trust has already been granted.";
    };
    carrierRevision = lib.mkOption {
      type = lib.types.ints.positive;
      description = "Revision recorded with every attempt dispatched by the declared archive carrier.";
    };
    legacyUnitDirectory = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "The exact directory of the old hand-linked units this Home owns the cutover from.";
    };
    schedule = lib.mkOption {
      type = lib.types.str;
      default = "*:0/10";
      description = "When systemd runs the archive sweep.";
    };
    settings = lib.mkOption {
      type = lib.types.attrsOf lib.types.anything;
      description = "Sweep paths, programs, and timing.";
      default = {
        inherit (cfg) flowUnit carrierDirectory carrierRevision;
        flow = "${current.directory}/${current.flow}";
        meta = "${current.directory}/${current.flowMeta}";
        journalctl = "${pkgs.systemd}/bin/journalctl";
        tmux = "${pkgs.tmux}/bin/tmux";
        env = "${pkgs.coreutils}/bin/env";
        ps = "${pkgs.procps}/bin/ps";
        claude = lib.getExe config.criomos.corePackages.claude;
        transcriptVersion = "2.1.358";
        model = "haiku";
        minimumAgeSeconds = 900;
        maximumAttempts = 2;
        columns = 150;
        lines = 40;
        querySeconds = 10;
        carrierSeconds = 40;
        pollSeconds = 1;
        projects = "${home}/.claude/projects";
        state = "${config.xdg.stateHome}/ended-archive/sweep.json";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = current.directory != null;
        message = "ended-archive needs the configured current Flow clients.";
      }
    ];

    xdg.configFile.${configPath}.source = settings;
    home.activation.endedArchiveEnrol = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      run ${pkgs.python3}/bin/python3 -Es ${program}/sweep.py --config ${settings} --initialise
    '';
    systemd.user.services.ended-archive = {
      Unit.Description = "Archive ended Claude seats of the local Flow";
      Service = {
        Type = "oneshot";
        UMask = "0077";
        StateDirectory = "ended-archive";
        StateDirectoryMode = "0700";
        RuntimeDirectory = "ended-archive";
        ExecStart = "${pkgs.python3}/bin/python3 -Es ${program}/sweep.py --config \"${config.xdg.configHome}/${configPath}\"";
      };
    };
    systemd.user.timers.ended-archive = {
      Unit.Description = "Sweep ended Claude seats";
      Timer = {
        OnCalendar = cfg.schedule;
        Persistent = false;
      };
      Install.WantedBy = [ "timers.target" ];
    };

    # Home takes over these two names from the exact links it replaces.
    # A regular file or a link to another generation is not ours to remove.
    home.activation.endedArchiveHandLinkedUnits = lib.mkIf (cfg.legacyUnitDirectory != null) (
      lib.hm.dag.entryBefore [ "checkLinkTargets" ] ''
        for unit in ended-archive.service ended-archive.timer; do
          for path in "${unitDir}/$unit" "${unitDir}/timers.target.wants/$unit"; do
            if [ -L "$path" ] && [ "$(readlink -- "$path")" = ${lib.escapeShellArg cfg.legacyUnitDirectory}/"$unit" ]; then
              run rm -- "$path"
            fi
          done
        done
      ''
    );
  };
}
