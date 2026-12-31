{
  config,
  lib,
  pkgs,
  horizon,
  user,
  ...
}:
let
  cfg = config.criomos.unison;
  synchronizations = user.synchronizations;
  localSynchronizations = builtins.filter (s: s.master == horizon.node.name) synchronizations;
  serviceName = s: "unison-${builtins.hashString "sha256" (builtins.toJSON s)}";
  profile =
    s:
    let
      localRoot = "${config.home.homeDirectory}/${s.tree}";
      replica = horizon.exNodes.${s.replica};
      remoteRoot = "ssh://${user.name}@${replica.criomeDomainName}/${config.home.homeDirectory}/${s.tree}";
    in
    pkgs.writeText "${serviceName s}.prf" (
      lib.concatStringsSep "\n" (
        [
          "root = ${localRoot}"
          "root = ${remoteRoot}"
          "repeat = watch"
          "batch = true"
          "prefer = ${localRoot}"
          "times = false"
          "sshcmd = ${cfg.sshPackage}/bin/ssh"
          "sshargs = ${
            lib.concatStringsSep " " [
              "-F"
              "none"
              "-oBatchMode=yes"
              "-oIdentityAgent=SSH_AUTH_SOCK"
              "-oIdentityFile=none"
              "-oUserKnownHostsFile=none"
              "-oGlobalKnownHostsFile=${cfg.knownHostsFile}"
              "-oStrictHostKeyChecking=yes"
              "-oPreferredAuthentications=publickey"
            ]
          }"
          "servercmd = ${cfg.remoteProgram}"
        ]
        ++ map (name: "ignore = Name ${name}") cfg.ignored
        ++ map (path: "ignore = Path ${path}") cfg.ignoredPaths
        ++ map (regex: "ignore = Regex ${regex}") cfg.ignoredRegexes
        ++ lib.concatMap (name: [
          "nodeletionpartial = Name ${name} -> ${localRoot}"
          "nodeletionpartial = Name ${name} -> ${remoteRoot}"
        ]) cfg.deletionProtectedNames
      )
      + "\n"
    );
  # Only a person can mend these, so systemd does not start the service again.
  endings =
    s:
    let
      filled = builtins.replaceStrings [ "{unit}" "{replica}" ] [ "${serviceName s}.service" s.replica ];
    in
    pkgs.writeText "${serviceName s}-endings.json" (
      builtins.toJSON ({
        inherit (cfg) hearingDelays notificationCommand notificationTimeout;
        endings = lib.mapAttrsToList (
          _: ending:
          ending
          // {
            text = filled ending.text;
            question =
              if ending.question == null then
                null
              else
                ending.question // { text = filled ending.question.text; };
          }
        ) cfg.endings;
      })
    );
  # Named "unison", which systemd writes before each line in the journal.
  runner =
    s:
    pkgs.writeShellScriptBin "unison" ''
      exec ${pkgs.python3}/bin/python3 -I ${./unison-endings.py} ${endings s} ${cfg.package}/bin/unison "$@"
    '';
in
{
  imports = [ ./returned.nix ];
  options.criomos.unison = {
    package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.unison;
      description = "Unison with its filesystem watcher, installed on the master.";
    };
    sshPackage = lib.mkOption {
      type = lib.types.package;
      default = pkgs.openssh;
      description = "SSH client used by Unison.";
    };
    remoteProgram = lib.mkOption {
      type = lib.types.str;
      default = "/run/current-system/sw/bin/unison";
      description = "Declared Unison executable on the replica.";
    };
    knownHostsFile = lib.mkOption {
      type = lib.types.strMatching "[^[:space:]]+";
      default = "/etc/ssh/ssh_known_hosts";
      description = "Cluster host keys declared by CriomOS, used exclusively; its path must be one Unison sshargs token.";
    };
    ignored = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [
        "result"
        "result-*"
        ".direnv"
      ];
      description = "Basenames excluded from synchronization.";
    };
    ignoredPaths = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Paths under the tree's root excluded from synchronization.";
    };
    ignoredRegexes = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      # Ignore only contents under target and target-<flow> directories.
      # Unison matches paths, not file types: the empty directory entries
      # and regular files with those names must still synchronize.
      default = [ "(.*/)?target(-[^/]*)?/.*" ];
      description = "Unison path regular expressions excluded from synchronization.";
    };
    deletionProtectedNames = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      # A peer can delete its empty directory entry; do not let that
      # recursively erase the other replica's ignored build output.
      # The same path-only guard blocks deletion of matching regular files
      # on either replica, while still letting their creation and edits travel.
      default = [ "{target,target-*}" ];
      description = "Unison basename globs whose deletions are blocked on both roots.";
    };
    identityAgent = lib.mkOption {
      type = lib.types.str;
      default = "%t/gnupg/S.gpg-agent.ssh";
      description = "Existing user SSH agent socket, with systemd specifiers.";
    };
    identityAgentUnit = lib.mkOption {
      type = lib.types.str;
      default = "gpg-agent.service";
      description = "User unit of that agent. Its journal says how a question for the passphrase ended.";
    };
    startedBy = lib.mkOption {
      type = lib.types.str;
      default =
        if horizon.node.behavesAs.edge or false then "graphical-session.target" else "default.target";
      description = "User unit that starts synchronization; a graphical master waits until it can display a passphrase prompt.";
    };
    startLimitBurst = lib.mkOption {
      type = lib.types.ints.positive;
      default = 3;
      description = "Maximum service starts within the start limit interval.";
    };
    startLimitInterval = lib.mkOption {
      type = lib.types.ints.positive;
      default = 300;
      description = "Positive service manager start limit interval in seconds.";
    };
    restartDelay = lib.mkOption {
      type = lib.types.str;
      default = "5s";
      description = "Delay after a failed synchronization process.";
    };
    notificationCommand = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = lib.optionals (horizon.node.behavesAs.edge or false) [
        "${pkgs.libnotify}/bin/notify-send"
        "--app-name=Unison"
        # A missed prompt can happen while the person is away. Keep the one
        # notice visible until he returns and dismisses it.
        "--expire-time=0"
        "--"
        "Unison synchronization paused"
      ];
      description = "Desktop command taking notice text as its last argument; empty means unit status and journal only.";
    };
    notificationTimeout = lib.mkOption {
      type = lib.types.ints.positive;
      default = 5;
      description = "Maximum seconds to wait for the notification command.";
    };
    hearingDelays = lib.mkOption {
      type = lib.types.listOf lib.types.ints.positive;
      default = [
        1
        1
        3
      ];
      description = "Seconds before each reading for a late entry in the agent journal.";
    };
    endings = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            exitStatus = lib.mkOption {
              type = lib.types.ints.between 4 125;
              description = "Status the service ends with, and is not started again after. Unison itself uses 0 to 3.";
            };
            said = lib.mkOption {
              type = lib.types.str;
              description = "Regular expression of the whole line, from Unison or its ssh, by which the ending is known.";
            };
            takenBack = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
              description = "Regular expression of a later line after which what was said no longer counts.";
            };
            notAfter = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
              description = "Regular expression of an earlier line after which what is said does not count.";
            };
            tries = lib.mkOption {
              type = lib.types.ints.positive;
              default = 1;
              description = "How often in a row Unison must end so before it is this ending; more than once for what may also pass by itself.";
            };
            pauseSeconds = lib.mkOption {
              type = lib.types.ints.unsigned;
              default = 5;
              description = "Seconds between two such tries.";
            };
            text = lib.mkOption {
              type = lib.types.str;
              description = "The last line the service says: what is wrong and what a person does. {unit} and {replica} are filled in.";
            };
            question = lib.mkOption {
              type = lib.types.nullOr (
                lib.types.submodule {
                  options = {
                    heard = lib.mkOption {
                      type = lib.types.listOf lib.types.str;
                      description = "Command that prints what was said by the program that asked him, as journalctl does with --output=json. {since} is a second before ssh said how it ended, in seconds.";
                    };
                    ended = lib.mkOption {
                      type = lib.types.str;
                      description = "Regular expression of the whole message that says how a question ended.";
                    };
                    refused = lib.mkOption {
                      type = lib.types.str;
                      description = "Regular expression of such a message where he refused. Every other end of a question counts as unanswered.";
                    };
                    unasked = lib.mkOption {
                      type = lib.types.str;
                      description = "Regular expression of such a message where the question could not be put to him at all. It is an ending only once he is back: then it is not his absence.";
                    };
                    text = lib.mkOption {
                      type = lib.types.str;
                      description = "What the service says while it waits for him. {unit} and {replica} are filled in.";
                    };
                  };
                }
              );
              default = null;
              description = "Where the ending is a question to him that may have gone unanswered: the service then does not end, but waits, and runs Unison again when he is back at the screen.";
            };
          };
        }
      );
      default = {
        passphraseRefused = {
          exitStatus = 77;
          # ssh says this only of the agent's own refusal. A replica that does
          # not accept the key says "Permission denied" alone.
          said = "sign_and_send_pubkey: signing failed for .* from agent: agent refused operation";
          # Another key of the agent was accepted.
          takenBack = "Connected \\[.*";
          text = "Stopped: the passphrase of the ssh key was refused, or could not be asked for, so {replica} was not reached. It is not asked for again by itself. To synchronize, run `systemctl --user start {unit}` and give the passphrase. Where no window comes, `journalctl --user-unit=${cfg.identityAgentUnit}` says why.";
          # ssh says the same of a window he closed and of one that nobody
          # answered; the agent tells them apart in its journal.
          question = {
            heard = [
              "${pkgs.systemd}/bin/journalctl"
              "--user-unit=${cfg.identityAgentUnit}"
              "--since=@{since}"
              "--output=json"
              "--output-fields=MESSAGE"
              "--no-pager"
            ];
            ended = "ssh sign request failed: .*";
            refused = "ssh sign request failed: (Operation cancelled|Bad passphrase)( <.*>)?";
            # So it says where it reaches no screen and no terminal.
            unasked = "ssh sign request failed: Inappropriate ioctl for device( <.*>)?";
            text = "Waiting: the passphrase window was missed or could not open, so Unison has not reached {replica}. It asks again on your return. To ask now, run `systemctl --user reload {unit}`.";
          };
        };
      };
      description = "Failures that only a person can mend. The service ends as failed at once, instead of trying again.";
    };
  };
  config = lib.mkIf (localSynchronizations != [ ]) {
    assertions = [
      {
        assertion =
          builtins.match "[^\n\r]*" config.home.homeDirectory != null
          && !(lib.hasPrefix " " config.home.homeDirectory)
          && !(lib.hasPrefix "\t" config.home.homeDirectory)
          && !(lib.hasSuffix " " config.home.homeDirectory)
          && !(lib.hasSuffix "\t" config.home.homeDirectory);
        message = "Unison cannot represent home path ${builtins.toJSON config.home.homeDirectory} in its profile";
      }
    ];
    home.packages = [ cfg.package ];
    criomos.returned.told = map (s: "${serviceName s}.service") localSynchronizations;
    home.file = builtins.listToAttrs (
      map (
        s: lib.nameValuePair ".unison/${serviceName s}.prf" { source = profile s; }
      ) localSynchronizations
    );
    systemd.user.services = builtins.listToAttrs (
      map (
        s:
        lib.nameValuePair (serviceName s) {
          Unit = {
            Description = "Unison ${s.tree} to ${s.replica}";
            X-Restart-Triggers = [ "${profile s}" ];
            # His coming to the screen is told first, so that a service this
            # login starts does not hear of it as a return.
            After = [
              "${config.criomos.returned.unit}.service"
            ]
            ++ lib.optional (cfg.startedBy == config.criomos.returned.login) cfg.startedBy;
            StartLimitBurst = cfg.startLimitBurst;
            StartLimitIntervalSec = cfg.startLimitInterval;
          };
          Service = {
            Type = "notify";
            ExecStart = "${runner s}/bin/unison ${serviceName s}";
            # Heard only while it waits for him, or while he is being asked.
            ExecReload = "${pkgs.coreutils}/bin/kill -USR1 $MAINPID";
            Environment = [ "SSH_AUTH_SOCK=${cfg.identityAgent}" ];
            Restart = "on-failure";
            RestartSec = cfg.restartDelay;
            RestartPreventExitStatus = lib.mapAttrsToList (_: ending: ending.exitStatus) cfg.endings;
          };
          Install.WantedBy = [ cfg.startedBy ];
        }
      ) localSynchronizations
    );
  };
}
