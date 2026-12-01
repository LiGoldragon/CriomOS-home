# A dedicated Curriculum Nexus, beside curriculum-nexus.service and touching
# none of it: its own runtime namespace, socket and context. It binds
# $XDG_RUNTIME_DIR/curriculum/curriculum.sock, so its XDG_RUNTIME_DIR is a
# directory of its own under the user's runtime directory, and the
# `curriculum` directory in it is made before it starts. It runs under env -i
# with exactly the variables below: the context it composes from, the
# refresh program, the roles file and the flow records. A Flow Nexus reaches
# it only by the socket its own configuration names; nothing derives the
# path or falls back to the shared Curriculum.
#
# Its two directories are declared as systemd user tmpfiles rules in their
# own file under ~/.config/user-tmpfiles.d, as the Nexus places are.
{
  config,
  lib,
  pkgs,
  user,
  ...
}:
let
  cfg = config.criomosHome.curriculumInstances;
  sizeAtLeast = (import ../../../../lib/horizon-user.nix { inherit lib; }).sizeAtLeast user.size;
  isolatedCommand = import ../../../../lib/isolated-command.nix { inherit lib pkgs; };
  absolute = lib.types.strMatching "/.+";
  directory = path: "d ${path} 0700 - - -";
  instance =
    { name, config, ... }:
    {
      options = {
        package = lib.mkOption {
          type = lib.types.package;
          description = "The Curriculum whose bin/curriculum-nexus the unit runs.";
        };
        runtimeHome = lib.mkOption {
          type = lib.types.strMatching "[^/].*";
          description = "Its XDG_RUNTIME_DIR, as a path under the user's runtime directory.";
        };
        psychesRepository = lib.mkOption {
          type = absolute;
          description = "CURRICULUM_PSYCHES_REPOSITORY_DIR.";
        };
        mindContext = lib.mkOption {
          type = absolute;
          description = "CURRICULUM_MIND_CONTEXT_DIR.";
        };
        fieldContext = lib.mkOption {
          type = absolute;
          description = "CURRICULUM_FIELD_CONTEXT_DIR.";
        };
        refreshProgram = lib.mkOption {
          type = absolute;
          description = "CURRICULUM_CONTEXT_REFRESH_PROGRAM: run before the registry is read.";
        };
        rolesFile = lib.mkOption {
          type = lib.types.nullOr absolute;
          default = null;
          description = "CURRICULUM_ROLES_FILE, the declared roles; null declares none.";
        };
        recordsDirectory = lib.mkOption {
          type = absolute;
          description = "CURRICULUM_RECORDS_DIR: the flow records startup composition reads.";
        };
        unit = lib.mkOption {
          type = lib.types.str;
          readOnly = true;
          default = "curriculum-${name}";
          description = "The instance's unit.";
        };
        socket = lib.mkOption {
          type = lib.types.str;
          readOnly = true;
          default = "${config.runtimeHome}/curriculum/curriculum.sock";
          description = "Its socket, as a path under the user's runtime directory.";
        };
      };
    };
in
{
  options.criomosHome.curriculumInstances = lib.mkOption {
    type = lib.types.attrsOf (lib.types.submodule instance);
    default = { };
    description = "Dedicated Curriculum Nexuses, each on its own socket.";
  };

  config = lib.mkIf (sizeAtLeast "Min" && cfg != { }) {
    xdg.configFile = lib.mapAttrs' (
      name: curriculum:
      let
        file = "user-tmpfiles.d/curriculum-${name}.conf";
      in
      lib.nameValuePair file {
        text = lib.concatMapStrings (path: directory path + "\n") [
          "%t/${curriculum.runtimeHome}"
          "%t/${curriculum.runtimeHome}/curriculum"
        ];
        onChange = ''
          run env XDG_RUNTIME_DIR="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}" \
            ${pkgs.systemd}/bin/systemd-tmpfiles --user --create "${config.xdg.configHome}/${file}"
        '';
      }
    ) cfg;

    systemd.user.services = lib.mapAttrs' (
      name: curriculum:
      lib.nameValuePair curriculum.unit {
        Unit = {
          Description = "Curriculum Nexus ${name}, on its own socket";
          After = [ "systemd-tmpfiles-setup.service" ];
        };
        Service = {
          Type = "simple";
          UMask = "0077";
          WorkingDirectory = "%t/${curriculum.runtimeHome}";
          ExecStart = isolatedCommand {
            variables = {
              XDG_RUNTIME_DIR = "%t/${curriculum.runtimeHome}";
              CURRICULUM_CONTEXT_LAYOUT = "2";
              CURRICULUM_PSYCHES_REPOSITORY_DIR = curriculum.psychesRepository;
              CURRICULUM_MIND_CONTEXT_DIR = curriculum.mindContext;
              CURRICULUM_FIELD_CONTEXT_DIR = curriculum.fieldContext;
              CURRICULUM_CONTEXT_REFRESH_PROGRAM = curriculum.refreshProgram;
              CURRICULUM_RECORDS_DIR = curriculum.recordsDirectory;
            }
            // lib.optionalAttrs (curriculum.rolesFile != null) {
              CURRICULUM_ROLES_FILE = curriculum.rolesFile;
            };
            argv = [ "${curriculum.package}/bin/curriculum-nexus" ];
          };
          Restart = "on-failure";
          RestartSec = "2s";
        };
        Install.WantedBy = [ "default.target" ];
      }
    ) cfg;
  };
}
