# The user's Curriculum Nexus at its place (Curriculum 0.4): one unit runs
# the pair launcher, which starts the Nexus and its translator and hands
# each the place and the admission. The Nexus serves curriculum.sock, once
# its configuration is Ready, and curriculum-meta.sock; the translator
# serves curriculum-translator.sock and curriculum-meta-translator.sock; all
# four are in $XDG_RUNTIME_DIR/nexus/<place>/. Its memory, curriculum.matrix,
# is in $XDG_STATE_HOME/nexus/<place>/. The place is declared by
# nexus-places.nix and shared with every other Nexus at it, so the unit
# names no RuntimeDirectory or StateDirectory and is ordered after the unit
# that makes the place.
#
# A pair ended by a signal leaves its sockets behind, and binding over them
# fails; the unit clears its own four before each start and after each stop,
# and nothing else at the place.
#
# The pair reads nothing from the environment. Its settings are a
# deployment, compiled here from the declared settings and written into the
# place's state before each start; the Nexus reads it only at the place's
# first use, while its Matrix keeps no configuration, and the Matrix's
# configuration wins after that (curriculum-meta Configure changes it). So
# the refresh program and the roles file are given by paths that outlive a
# Home generation: links under $XDG_CONFIG_HOME/curriculum/<place>/ that each
# generation points at its own program and file.
#
# The clients, curriculum and curriculum-meta, are on PATH; they read their
# place from ~/.config/nexus/curriculum.datom, `{ <place> }`, declared here.
# The Primary skills writer follows this Curriculum's context
# (context-skills.nix).
{
  config,
  lib,
  pkgs,
  user,
  ...
}:
let
  cfg = config.criomosHome.curriculum;
  data = builtins.fromJSON (builtins.readFile ./curriculum.json);
  places = config.criomosHome.nexusPlaces;
  sizeAtLeast = (import ../../../../lib/horizon-user.nix { inherit lib; }).sizeAtLeast user.size;
  absolute = lib.types.strMatching "/.+";
  program = name: "${cfg.package}/bin/${data.programs.${name}}";
  runtime = "%t/nexus/${cfg.place}";
  state = "%S/nexus/${cfg.place}";
  # The place as the launcher takes it: its name and its two directories.
  placeDatom = "{ «${cfg.place}» «${runtime}» «${state}» }";
  links = data.settingLinks;
  linkDirectory = "${links.directory}/${cfg.place}";
  linked = name: "${config.xdg.configHome}/${linkDirectory}/${links.${name}}";
  # The settings, in the contract's SettingName order, as
  # curriculum-compile-deployment reads them: one vector of Sets.
  settings = pkgs.writeText "curriculum-${cfg.place}-settings.datom" (
    lib.concatStringsSep "\n" (
      [
        "[ PsycheRepository.«${cfg.psycheRepository}»"
        "  MindContext.«${cfg.mindContext}»"
        "  FieldContext.«${cfg.fieldContext}»"
        "  RefreshProgram.«${linked "refreshProgram"}»"
        "  RecordsDirectory.«${cfg.recordsDirectory}»"
      ]
      ++ lib.optional (cfg.rolesFile != null) "  RolesFile.Some.«${linked "rolesFile"}»"
      ++ [ "]" ]
    )
    + "\n"
  );
  deployment = pkgs.runCommand "curriculum-${cfg.place}-deployment" { passthru = { inherit settings; }; } ''
    ${program "compileDeployment"} < ${settings} > $out
  '';
  clearSockets = pkgs.writeShellScript "clear-curriculum-sockets" ''
    cd -- "$1"
    ${pkgs.coreutils}/bin/rm -f -- ${lib.escapeShellArgs data.sockets}
  '';
  clients = pkgs.runCommand "curriculum-clients" { } ''
    mkdir -p $out/bin
    for client in ${lib.escapeShellArgs data.programs.clients}; do
      ln -s ${cfg.package}/bin/$client $out/bin/$client
    done
  '';
  launch = lib.concatStringsSep " " [
    (program "pair")
    (lib.escapeShellArg placeDatom)
    (program "nexus")
    (program "translator")
    (toString data.admission.frameDeadlineMilliseconds)
    (toString data.admission.frameCapacityBytes)
    (toString data.admission.retryDelayMilliseconds)
    (toString data.text.nodeLimit)
    (toString data.text.depthLimit)
  ];
in
{
  options.criomosHome.curriculum = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Run the user's Curriculum at its place, with its clients and the Primary workspace's skills.";
    };
    place = lib.mkOption {
      type = lib.types.nullOr (lib.types.strMatching "[a-z][a-z0-9-]*");
      default = null;
      description = "The place the user's Curriculum runs at, one of criomosHome.nexusPlaces.places; null runs none.";
    };
    package = lib.mkOption {
      type = lib.types.package;
      description = "The Curriculum, built with its text feature: the pair launcher, the Nexus, the translator, the deployment compiler and the clients.";
    };
    psycheRepository = lib.mkOption {
      type = absolute;
      description = "PsycheRepository: the psyche-belief checkout.";
    };
    mindContext = lib.mkOption {
      type = absolute;
      description = "MindContext: the mind-belief checkout.";
    };
    fieldContext = lib.mkOption {
      type = absolute;
      description = "FieldContext: the field-belief checkout.";
    };
    contextRef = lib.mkOption {
      type = lib.types.nullOr (lib.types.strMatching "refs/.+");
      default = null;
      description = "The ref at which each context checkout holds the commit Curriculum composes from, which a reader of its context follows; null names none.";
    };
    refreshProgram = lib.mkOption {
      type = lib.types.path;
      description = "RefreshProgram: run with no argument before each public read; the setting names its link.";
    };
    rolesFile = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      description = "RolesFile: the declared roles; the setting names its link. Null declares none.";
    };
    recordsDirectory = lib.mkOption {
      type = absolute;
      description = "RecordsDirectory: the flow records startup composition reads.";
    };
    unit = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = "${data.component}-${toString cfg.place}";
      description = "The unit running the pair launcher.";
    };
    deployment = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = deployment;
      description = "The compiled deployment, written into the place's state before each start.";
    };
    clients = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = clients;
      description = "curriculum and curriculum-meta, on PATH.";
    };
  };

  config = lib.mkIf (sizeAtLeast "Min" && cfg.enable && cfg.place != null) {
    assertions = [
      {
        assertion = builtins.elem cfg.place places.places;
        message = "criomosHome.curriculum.place ${cfg.place} is not one of criomosHome.nexusPlaces.places.";
      }
    ];
    home.packages = [ clients ];
    xdg.configFile = {
      ${data.clientConfiguration}.text = ''
        { ${cfg.place} }
      '';
      "${linkDirectory}/${links.refreshProgram}".source = cfg.refreshProgram;
    }
    // lib.optionalAttrs (cfg.rolesFile != null) {
      "${linkDirectory}/${links.rolesFile}".source = cfg.rolesFile;
    };
    systemd.user.services.${cfg.unit} = {
      Unit = {
        Description = "Curriculum Nexus at ${cfg.place}";
        After = [ places.unit ];
      };
      Service = {
        Type = "exec";
        UMask = "0077";
        ExecStartPre = [
          "${clearSockets} ${runtime}"
          "${pkgs.coreutils}/bin/install -m 0600 -T ${deployment} ${state}/${data.deploymentFile}"
        ];
        ExecStart = launch;
        ExecStopPost = "${clearSockets} ${runtime}";
        Restart = "on-failure";
        RestartSec = data.restartDelay;
      };
      Install.WantedBy = [ "default.target" ];
    };
  };
}
