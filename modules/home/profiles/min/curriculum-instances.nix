# A dedicated Curriculum Nexus, beside any other and touching none of it:
# its own runtime namespace, socket and context. It binds
# $XDG_RUNTIME_DIR/curriculum/curriculum.sock, so its XDG_RUNTIME_DIR is a
# directory of its own under the user's runtime directory, and the
# `curriculum` directory in it is made before it starts. It runs under env -i
# with exactly the variables below: the context it composes from, the
# refresh program, the roles file, the flow records and, for a tracking
# refresh program, its declaration. A Flow Nexus reaches
# it only by the socket its own configuration names; nothing derives the
# path or falls back to another Curriculum. The bare curriculum client
# reaches the one instance named in curriculum.nix.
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
        contextRef = lib.mkOption {
          type = lib.types.nullOr (lib.types.strMatching "refs/.+");
          default = null;
          description = "The ref at which each of its context checkouts holds the commit it composes from, which a reader of its context follows; null names none.";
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
              CURRICULUM_CONTEXT_LAYOUT = "2";
              CURRICULUM_PSYCHES_REPOSITORY_DIR = curriculum.psychesRepository;
              CURRICULUM_MIND_CONTEXT_DIR = curriculum.mindContext;
              CURRICULUM_FIELD_CONTEXT_DIR = curriculum.fieldContext;
              CURRICULUM_CONTEXT_REFRESH_PROGRAM = curriculum.refreshProgram;
              CURRICULUM_RECORDS_DIR = curriculum.recordsDirectory;
            }
            // lib.optionalAttrs (curriculum.rolesFile != null) {
              CURRICULUM_ROLES_FILE = curriculum.rolesFile;
            }
            // lib.optionalAttrs (curriculum.trackingConfig != null) {
              CURRICULUM_TRACKING_CONFIG = curriculum.trackingConfig;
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
