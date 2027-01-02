# Keep the unit names: the switch stops both release processes before
# starting the transfer. Only the legacy state directory is shared.
{
  config,
  inputs,
  lib,
  pkgs,
  user,
  ...
}:
let
  cfg = config.criomosHome.energyNexus;
  places = config.criomosHome.nexusPlaces;
  runtime = import ../../../../lib/user-runtime-activation.nix;
  source = "%S/nexus/${cfg.place}";
  place = "${source}/energy";
  flow = "%S/${config.criomosHome.parallelFlow.name}/flow/nexus";
  transfer = "energy-import.service";
  system = pkgs.stdenv.hostPlatform.system;
  say = inputs.energy-say.packages.${system}.translator;
  sizeAtLeast = (import ../../../../lib/horizon-user.nix { inherit lib; }).sizeAtLeast user.size;
  package = inputs.energy-nexus.packages.${pkgs.stdenv.hostPlatform.system}.default;
  clients = pkgs.runCommand "energy-nexus-clients" { } ''
    mkdir -p $out/bin
    ln -s ${say}/bin/say $out/bin/say
    for client in energy-transfer energy-pace; do
      ln -s ${package}/bin/$client $out/bin/$client
    done
  '';
  service = binary: sockets: {
    Type = "notify";
    UMask = "0077";
    WorkingDirectory = place;
    ExecStartPre = "${pkgs.coreutils}/bin/rm -f -- ${lib.concatStringsSep " " sockets}";
    ExecStart = "${package}/bin/${binary}";
    Restart = "on-failure";
    RestartSec = "2s";
  };
in
{
  options.criomosHome.energyNexus = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = config.criomosHome.flowAgentStack.enable;
    };
    place = lib.mkOption {
      type = lib.types.str;
      default = "main";
      description = "The place the Energy Nexus runs at; one of criomosHome.nexusPlaces.places.";
    };
    unit = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = "energy-nexus";
      description = "The daemon's unit.";
    };
    translatorUnit = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = "energy-translator";
      description = "The translator's unit; the daemon's is bound to it.";
    };
    package = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = package;
    };
    clients = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = clients;
      description = "say, energy-transfer and energy-pace, on PATH.";
    };
  };

  config = lib.mkIf (sizeAtLeast "Min" && cfg.enable) {
    assertions = [
      {
        assertion = builtins.elem cfg.place places.places;
        message = "criomosHome.energyNexus.place ${cfg.place} is not one of criomosHome.nexusPlaces.places.";
      }
    ];
    home.packages = [ clients ];
    xdg.configFile."user-tmpfiles.d/energy-nexus.conf" = {
      text = "d ${place} 0700 - - -\n";
      onChange = ''
        (
          ${runtime.root}
          ${runtime.whenAvailable ''
            if [[ -S $runtimeRoot/bus ]]; then
              run env XDG_RUNTIME_DIR="$runtimeRoot" \
                ${pkgs.systemd}/bin/systemd-run --user --wait --pipe --collect --quiet --service-type=exec -- \
                ${pkgs.systemd}/bin/systemd-tmpfiles --user --create "${config.xdg.configHome}/user-tmpfiles.d/energy-nexus.conf"
            fi
          ''}
        )
      '';
    };
    systemd.user.services.energy-import = {
      Unit = {
        Description = "Admit Energy version six at ${cfg.place}";
        After = [ places.unit ];
        ConditionPathExists = "!${place}/matrix.signal";
        Before = [
          "${cfg.translatorUnit}.service"
          "${cfg.unit}.service"
        ];
      };
      Service = {
        Type = "oneshot";
        WorkingDirectory = place;
        UMask = "0077";
        ExecStart = "${package}/bin/energy-transfer import ${source} ${flow}";
      };
    };
    systemd.user.services.${cfg.translatorUnit} = {
      Unit = {
        Description = "Energy Nexus translator at ${cfg.place}";
        After = [
          places.unit
          transfer
        ];
        Requires = [ transfer ];
      };
      Service = service "energy-translator" [
        "translator"
        "translator-meta"
        "tuning"
      ];
      Install.WantedBy = [ "default.target" ];
    };
    systemd.user.services.${cfg.unit} = {
      Unit = {
        Description = "Energy Nexus daemon at ${cfg.place}";
        After = [
          places.unit
          transfer
          "${cfg.translatorUnit}.service"
        ];
        Requires = [ transfer ];
        BindsTo = [ "${cfg.translatorUnit}.service" ];
      };
      Service =
        service "energy-nexus-daemon" [
          "nexus"
          "nexus-meta"
        ]
        // {
          # Keep the source locked against a concurrent release start.
          ExecStart = "${pkgs.util-linux}/bin/flock --no-fork --nonblock ${source}/energy.lock ${package}/bin/energy-nexus-daemon";
        };
      Install.WantedBy = [
        "default.target"
        "${cfg.translatorUnit}.service"
      ];
    };
  };
}
