# A dedicated Curriculum Nexus, beside curriculum-nexus.service and touching
# none of it: its own runtime namespace, socket and context. It binds
# $XDG_RUNTIME_DIR/curriculum/curriculum.sock, so its XDG_RUNTIME_DIR is a
# directory of its own under the user's runtime directory, and the
# `curriculum` directory in it is made before it starts. It runs under env -i
# with exactly the variables below: the context it composes from, the
# refresh program, the roles file, the flow records and, for a tracking
# refresh program, its declaration. A Flow Nexus reaches
# it only by the socket its own configuration names; nothing derives the
# path or falls back to the shared Curriculum.
#
# Its two directories are owned directories (owned-directories.nix), made
# by activation, parent-first, before any unit starts, and declared besides
# as systemd user tmpfiles rules, parent-first, in their own file under
# ~/.config/user-tmpfiles.d, as the Nexus places are.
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
  # Its two directories under the user's runtime directory, parent-first.
  runtimeDirectories = curriculum: [
    curriculum.runtimeHome
    "${curriculum.runtimeHome}/curriculum"
  ];
  instance =
    { name, config, ... }:
    {
      options = {
        package = lib.mkOption {
          type = lib.types.package;
          description = "The package that supplies the Curriculum executables.";
        };
        command = lib.mkOption {
          type = lib.types.nonEmptyListOf lib.types.str;
          default = [ "${config.package}/bin/curriculum-nexus" ];
          description = "The instance's launcher and its systemd-escaped arguments.";
        };
        contextEnvironment = lib.mkOption {
          type = lib.types.attrsOf lib.types.str;
          default = {
            CURRICULUM_CONTEXT_LAYOUT = "2";
            CURRICULUM_PSYCHES_REPOSITORY_DIR = config.psychesRepository;
            CURRICULUM_MIND_CONTEXT_DIR = config.mindContext;
            CURRICULUM_FIELD_CONTEXT_DIR = config.fieldContext;
            CURRICULUM_CONTEXT_REFRESH_PROGRAM = config.refreshProgram;
            CURRICULUM_RECORDS_DIR = config.recordsDirectory;
          }
          // lib.optionalAttrs (config.rolesFile != null) {
            CURRICULUM_ROLES_FILE = config.rolesFile;
          }
          // lib.optionalAttrs (config.trackingConfig != null) {
            CURRICULUM_TRACKING_CONFIG = config.trackingConfig;
          };
          description = "The context variables consumed by the instance's launcher.";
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
        environment = lib.mkOption {
          type = lib.types.attrsOf lib.types.str;
          default = { };
          description = "The instance's additional environment, including any declared state roots and refresh selector.";
        };
        workingDirectory = lib.mkOption {
          type = lib.types.nullOr absolute;
          default = null;
          description = "An optional working directory outside the instance runtime.";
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
        trackingConfig = lib.mkOption {
          type = lib.types.nullOr absolute;
          default = null;
          description = "CURRICULUM_TRACKING_CONFIG: the declaration a tracking refresh program reads; null names none.";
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
  imports = [ ./owned-directories.nix ];

  options.criomosHome.curriculumInstances = lib.mkOption {
    type = lib.types.attrsOf (lib.types.submodule instance);
    default = { };
    description = "Dedicated Curriculum Nexuses, each on its own socket.";
  };

  config = lib.mkIf (sizeAtLeast "Min" && cfg != { }) {
    criomosHome.ownedDirectories.runtime = lib.concatMap runtimeDirectories (lib.attrValues cfg);
    xdg.configFile = lib.mapAttrs' (
      name: curriculum:
      lib.nameValuePair "user-tmpfiles.d/curriculum-${name}.conf" {
        text = lib.concatMapStrings (path: directory "%t/${path}" + "\n") (runtimeDirectories curriculum);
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
          WorkingDirectory = if curriculum.workingDirectory != null then curriculum.workingDirectory else "%t/${curriculum.runtimeHome}";
          ExecStart = isolatedCommand {
            variables = curriculum.environment // {
              XDG_RUNTIME_DIR = "%t/${curriculum.runtimeHome}";
            }
            // curriculum.contextEnvironment;
            argv = curriculum.command;
          };
          Restart = "on-failure";
          RestartSec = "2s";
        };
        Install.WantedBy = [ "default.target" ];
      }
    ) cfg;
  };
}
