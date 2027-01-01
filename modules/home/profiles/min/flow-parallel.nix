# An explicit, separately declared Flow place. It selects no default
# client, has its own login policy, and takes no incumbent store.
{ config, inputs, lib, pkgs, ... }:
let
  cfg = config.criomosHome.parallelFlow;
  declaration = builtins.fromJSON (builtins.readFile ./flow-parallel.json);
  inherit (lib) mkIf mkOption types;
  system = pkgs.stdenv.hostPlatform.system;
  flowSource = inputs.flow-parallel;
  herdrSource = inputs.herdr;
  curriculumSource = inputs.curriculum-parallel;
  curriculumWorkspace = curriculumSource.inputs.base.lib.workspace.${system} {
    cargoNix = curriculumSource.outPath + "/Cargo.nix";
  };
  stem = cfg.name;
  root = "${config.xdg.stateHome}/${stem}";
  flow = "${stem}-nexus";
  translator = "${stem}-translator";
  herdr = "${stem}-herdr";
  gateway = "${stem}-hermes";
  curriculum = "${stem}-curriculum";
  target = "${stem}.target";
  prerequisites = map (name: "${name}.service") (
    [ herdr curriculum ] ++ lib.optional (cfg.hermes != null) gateway
  );
  units = prerequisites ++ [ "${translator}.service" "${flow}.service" ];
  flowBin = "${cfg.flowPackage}/bin";
  curriculumBin = "${cfg.curriculumPackage}/bin";
  settings = pkgs.writeText "${stem}-settings.datom" cfg.settings;
  programs = pkgs.writeText "${stem}-programs.datom" cfg.programs;
  curriculumDatom = pkgs.writeText "${stem}-curriculum.datom" cfg.curriculumDeployment;
  deployment = pkgs.runCommand "${stem}-deployment" {} ''
    cp ${settings} settings.datom
    cp ${programs} programs.datom
    ${flowBin}/flow-compile
    install -D settings.signal "$out/settings.signal"
    install -D programs.signal "$out/programs.signal"
    ${curriculumBin}/curriculum-compile-deployment < ${curriculumDatom} > "$out/curriculum.deployment"
  '';
  seed = name: path: pkgs.writeShellScript "${stem}-seed-${name}" ''
    set -eu
    cd ${lib.escapeShellArg path}
    if [ ! -e ${lib.escapeShellArg name} ]; then
      ${pkgs.coreutils}/bin/install -m0600 ${deployment}/${name} "${name}.new"
      ${pkgs.coreutils}/bin/mv -T "${name}.new" ${lib.escapeShellArg name}
    fi
  '';
  directory = suffix: "${root}/${suffix}";
  service = suffix: declaration.restart.service // {
    Type = "exec";
    UMask = "0077";
    StateDirectory = "${stem}/${suffix}";
    StateDirectoryMode = "0700";
    WorkingDirectory = directory suffix;
  };
  member = declaration.restart.unit // { PartOf = [ target ]; };
  herdrHome = directory "herdr";
  herdrLocation = [
    "HOME=${herdrHome}"
    "XDG_CONFIG_HOME=${herdrHome}"
    "XDG_DATA_HOME=${herdrHome}/data"
    "XDG_STATE_HOME=${herdrHome}/state"
    "XDG_CACHE_HOME=${herdrHome}/cache"
    "HERDR_CONFIG_PATH=${cfg.herdrConfig}"
  ];
  binaries = lib.makeBinPath (
    [ cfg.flowPackage pkgs.coreutils pkgs.bash ] ++ cfg.harnessPackages
    ++ lib.optional (cfg.hermes != null) cfg.hermes.package
  );
  detection = "${herdrHome}/herdr/agent-detection";
  additions = lib.mapAttrs (_: file: ./. + "/${file}") declaration.agentDetectionAdditions;
  prepareHerdr = pkgs.writeShellScript "${stem}-prepare-herdr" ''
    set -eu
    ${pkgs.coreutils}/bin/install -d -m0700 ${lib.escapeShellArg detection}
    ${lib.concatMapStringsSep "\n" (name: ''
      ${pkgs.coreutils}/bin/cat \
        ${herdrSource}/src/detect/manifests/${name}.toml \
        ${flowSource}/runs/${name}.toml ${lib.optionalString (additions ? ${name}) "${additions.${name}}"} > ${lib.escapeShellArg "${detection}/${name}.toml"}
    '') declaration.agentDetection}
  '';
  removeSockets = names: "${pkgs.coreutils}/bin/rm -f -- ${lib.escapeShellArgs names}";
  prepareFlow = seed "settings.signal" (directory "flow");
  prepareTranslator = seed "programs.signal" (directory "flow");
  prepareCurriculum = seed "curriculum.deployment" (directory "curriculum");
  flowClient = name: kind: pkgs.writeShellScript "${name}-${stem}" ''
    unset FLOW_ID
    export FLOW_SOCKET=${lib.escapeShellArg (directory "flow" + "/${kind}")}
    exec ${lib.escapeShellArg "${flowBin}/flow"} "$@"
  '';
  herdrClient = pkgs.writeShellScript "herdr-${stem}" ''
    exec ${pkgs.coreutils}/bin/env ${lib.escapeShellArgs herdrLocation} \
      ${lib.escapeShellArgs [ "${cfg.herdrPackage}/bin/herdr" "--session" stem ]} "$@"
  '';
in
{
  imports = [ ./flow-parallel-place.nix ];

  options.criomosHome.parallelFlow = {
    clients = mkOption {
      type = types.package;
      readOnly = true;
      description = "The two matched clients and the Herdr client of this running place.";
    };
    enable = lib.mkEnableOption "a separately declared Flow place";
    name = mkOption {
      type = types.strMatching "[a-z][a-z0-9-]*";
      description = "The service group and private state directory name.";
    };
    flowPackage = mkOption {
      type = types.package;
      default = flowSource.packages.${system}.default;
      description = "The matched Flow programs of this place.";
    };
    curriculumPackage = mkOption {
      type = types.package;
      default = curriculumWorkspace.binaries declaration.curriculumPackage declaration.curriculumFeatures;
      description = "The Curriculum compiled with the contract used by this Flow.";
    };
    herdrPackage = mkOption {
      type = types.package;
      default = pkgs.callPackage ../../../../packages/herdr { inherit inputs; };
    };
    contextSources = mkOption {
      type = types.submodule {
        options = lib.genAttrs [ "psyche" "mind" "field" ] (_: mkOption { type = types.str; });
      };
      description = "The authored context source paths for this place's Curriculum.";
    };
    settings = mkOption { type = types.lines; };
    programs = mkOption { type = types.lines; };
    curriculumDeployment = mkOption { type = types.lines; };
    curriculumArguments = mkOption { type = types.listOf types.str; };
    herdrConfig = mkOption {
      type = types.path;
      default = "${flowSource}/runs/herdr.toml";
    };
    herdrEnvironment = mkOption { type = types.listOf types.str; default = []; };
    flowEnvironment = mkOption {
      type = types.listOf types.str;
      default = declaration.flowEnvironment;
      description = "Environment of this place's Flow Nexus and translator.";
    };
    harnessPackages = mkOption {
      type = types.listOf types.package;
      default = [
        (pkgs.callPackage ../../../../owned-agents/claude-code {})
        (pkgs.callPackage ../../../../owned-agents/codex {})
        (pkgs.callPackage ../../../../packages/opencode { releaseFile = ./flow-parallel-opencode.json; })
      ];
    };
    hermes = mkOption {
      type = types.nullOr (types.submodule {
        options = {
          package = mkOption {
            type = types.package;
            default = inputs.hermes-parallel.packages.${system}.minimal.override declaration.hermes;
          };
          configuration = mkOption { type = types.lines; };
          environment = mkOption { type = types.listOf types.str; default = []; };
        };
      });
      default = null;
    };
  };

  config = mkIf cfg.enable {
    criomosHome.parallelFlow.clients = pkgs.runCommand "flow-clients-${stem}" { } ''
      mkdir -p "$out/bin"
      ln -s ${flowClient "flow" "translator"} "$out/bin/flow"
      ln -s ${flowClient "flow-meta" "translator-meta"} "$out/bin/flow-meta"
      ln -s ${herdrClient} "$out/bin/herdr"
    '';
    home.file = {
      ".local/bin/flow-${stem}".source = flowClient "flow" "translator";
      ".local/bin/flow-meta-${stem}".source = flowClient "flow-meta" "translator-meta";
      ".local/bin/herdr-${stem}".source = herdrClient;
    };
    systemd.user.targets.${stem} = {
      Unit = {
        Description = "Flow at ${stem}";
        Wants = units;
        After = units;
      };
      Install = lib.optionalAttrs (declaration.loginWantedBy != [ ]) {
        WantedBy = declaration.loginWantedBy;
      };
    };
    systemd.user.services = {
      ${flow} = {
        Unit = member // {
          Wants = prerequisites ++ [ "${translator}.service" ];
          After = prerequisites ++ [ "${translator}.service" ];
        };
        Service = service "flow" // {
          Environment = cfg.flowEnvironment;
          StateDirectory = map (suffix: "${stem}/${suffix}") [ "flow" "flows" "work" "claude" "codex" ];
          ExecStartPre = [ "${prepareFlow}" (removeSockets [ "nexus" "nexus-meta" ]) ];
          ExecStart = "${flowBin}/flow-nexus";
        };
      };
      ${translator} = {
        Unit = member;
        Service = service "flow" // {
          Environment = cfg.flowEnvironment ++ [ "PATH=${binaries}" ];
          ExecStartPre = [ "${prepareTranslator}" (removeSockets [ "translator" "translator-meta" "tuning" ]) ];
          ExecStart = "${flowBin}/flow-translator";
        };
      };
      ${herdr} = {
        Unit = member;
        Service = service "herdr" // {
          Environment = cfg.herdrEnvironment ++ herdrLocation ++ [ "PATH=${binaries}" ];
          ExecStartPre = "${prepareHerdr}";
          ExecStart = lib.escapeShellArgs [ "${cfg.herdrPackage}/bin/herdr" "--session" stem "server" ];
        };
      };
      ${curriculum} = {
        Unit = member;
        Service = service "curriculum" // {
          KillMode = "mixed";
          Environment = [
            "HOME=${directory "curriculum"}"
            "XDG_CONFIG_HOME=${directory "curriculum"}"
          ];
          ExecStartPre = [ "${prepareCurriculum}" ];
          ExecStart = lib.escapeShellArgs ([ "${curriculumBin}/curriculum-pair" ] ++ cfg.curriculumArguments);
        };
      };
    } // lib.optionalAttrs (cfg.hermes != null) {
      ${gateway} = {
        Unit = member;
        Service = service "hermes" // {
          Environment = cfg.hermes.environment ++ [
            "HOME=${directory "hermes"}"
            "HERMES_HOME=${directory "hermes"}"
            "PATH=${binaries}"
          ];
          ExecStartPre = pkgs.writeShellScript "${stem}-prepare-hermes" ''
            set -eu
            ${pkgs.coreutils}/bin/install -d -m0700 plugins
            ${pkgs.coreutils}/bin/ln -sTf ${flowSource}/hermes plugins/flow
            ${pkgs.coreutils}/bin/install -m0600 ${pkgs.writeText "${stem}-hermes.yaml" cfg.hermes.configuration} config.yaml
          '';
          ExecStart = "${cfg.hermes.package}/bin/hermes gateway run";
        };
      };
    };
  };
}
