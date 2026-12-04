# A dedicated Herdr server for one named session, beside the declared
# herdr-server and touching none of it. It runs `herdr --session <name>
# server` under env -i with its isolated roots (isolated-roots.nix), except
# its configuration root: XDG_CONFIG_HOME is the session's own configRoot, a
# directory no other unit's XDG_CONFIG_HOME names. The stock Herdr places the
# named session's API socket at <configRoot>/herdr/sessions/<name>/herdr.sock,
# and the client socket beside it. A Flow Nexus that drives the session is
# given that root and that name as data in its typed Nexus configuration
# (HerdrConfigRoot, HerdrSessionName) and sets XDG_CONFIG_HOME to the root on
# its Herdr child commands only; its own environment names no Herdr root, so
# nothing finds the session by ambient discovery. No HERDR_SOCKET_PATH or
# HERDR_CLIENT_SOCKET_PATH reaches the server, and no default session stands
# behind it.
#
# A server in the user manager's environment may also have a configuration
# root of its own: it then runs with the user's HOME, runtime directory and
# graphical session, and only XDG_CONFIG_HOME replaced by that root, so its
# sockets and herdr/config.toml are apart from every other session's while
# its panes keep the user's environment. A pane inherits that root as its
# XDG_CONFIG_HOME, so a program run in it that reads the user's
# configuration is given XDG_CONFIG_HOME back explicitly.
#
# The configuration root is an owned directory (owned-directories.nix),
# made by activation before any unit starts, and declared besides as a
# systemd user tmpfiles rule in its own file under ~/.config/user-tmpfiles.d,
# as the isolated roots are.
#
# The unit follows the declared herdr-server: Type=exec, no restart, kill of
# its control group, in app.slice. The handover guard of herdr.nix matches
# only a bare `herdr server`, so this server never trips it.
#
# A session with a configuration root of its own may declare its Herdr
# configuration here (configText), written at <configRoot>/herdr/config.toml.
# Herdr reads that file only when its server starts and when it is told to
# reload; it watches nothing. So when an activation changes the file (the
# previous generation's differs from this one's, or had none) and the
# session's server was already running before units were reloaded, and is
# the same invocation after, the activation tells that server to reload its
# configuration (`herdr --session <name> server reload-config`), live: no
# pane, agent or process is restarted. An unchanged file, a stopped server,
# a server started by this activation (it read the new file at start) and a
# session with no unit (started elsewhere) are left alone (khdb, e6u6).
#
# The comparison tells a file that is genuinely absent from the previous
# generation (no previous generation, or none at that path, the directory
# above it readable) apart from a comparison that failed (cmp exits above 1,
# this generation has no file, or a directory on the way cannot be read): the
# first counts as changed, the second is reported and reloads nothing. A
# reload counts as done only when Herdr answers exit status 0 and exactly one
# JSON reply on stdout: an envelope with an id and no error, result.type
# "config_reload", result.status "applied" and an array of diagnostics that is
# empty (herdrSessionReloadStatus, parsed with jq). Herdr answers "partial" or
# "failed" with exit status 0 when the file has invalid sections or is not
# TOML, and then keeps its current settings for them. stderr is reported, never
# parsed; an error envelope, a missing, null or malformed field, a second
# document and no reply at all are not applied.
#
# A reload that is refused, failed, partial or malformed, and a comparison
# that failed, are reported (errorEcho) and do not fail the activation, but
# they leave a marker, the session's configNotLoadedMarker,
# <xdg.stateHome>/herdr-sessions/<name>/config-not-loaded, naming the
# generation, the server's invocation and the reason: the running server may
# not hold this generation's configuration, and a readiness check that finds
# the marker for the running invocation is not green. A successful reload
# removes it, and so do a server started anew by this activation and a
# server no longer running, since a server reads the file at start. An
# unchanged file leaves it in place: the server still holds what it held.
#
# The one reload failure that is fatal: a marker that cannot be written, or a
# stale marker that cannot be removed, fails the activation (kept so on
# purpose, khdb, o80u), so that the outcome never passes silently as applied
# and "reloaded" is never printed before the marker is gone.
{
  config,
  lib,
  pkgs,
  user,
  ...
}:
let
  cfg = config.criomosHome.herdrSessions;
  userConfigHome = config.xdg.configHome;
  stateHome = config.xdg.stateHome;
  isolatedSessions = lib.filter (server: server.configRoot != null) (lib.attrValues cfg);
  rootSets = config.criomosHome.isolatedRoots;
  sizeAtLeast = (import ../../../../lib/horizon-user.nix { inherit lib; }).sizeAtLeast user.size;
  isolatedCommand = import ../../../../lib/isolated-command.nix { inherit lib pkgs; };
  home = config.home.homeDirectory;
  # The sessions whose configuration Home writes here, by name.
  configuredSessions = lib.filterAttrs (name: server: server.configText != null) cfg;
  configPath = server: "${lib.removePrefix "${home}/" server.configRoot}/herdr/config.toml";
  # The sessions an activation may reload: configured here and held as a unit.
  reloadedSessions = lib.imap0 (index: name: {
    inherit index name;
    server = cfg.${name};
  }) (lib.attrNames (lib.filterAttrs (name: server: server.userManagerUnit) configuredSessions));
  invocationVariable = session: "herdrSessionInvocation${toString session.index}";
  # The user manager, reached as reloadSystemd reaches it: a Lojix
  # activation runs without XDG_RUNTIME_DIR.
  systemctl = ''env XDG_RUNTIME_DIR="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}" ${pkgs.systemd}/bin/systemctl'';
  cmp = "${pkgs.diffutils}/bin/cmp";
  jq = "${pkgs.jq}/bin/jq";
  # The reload, once per activation script; each reloadable session calls
  # herdrSessionReload after reloadSystemd with its InvocationID from before.
  reloadFunctions = ''
    # <previous file, empty without a previous generation> <this file>:
    # prints changed, unchanged, or error: and why.
    herdrSessionConfigurationChange() {
      local old="$1" new="$2" parent rc
      if [ ! -e "$new" ]; then
        echo "error: this generation has no $new"
        return 0
      fi
      if [ -z "$old" ]; then
        echo changed
        return 0
      fi
      if [ ! -e "$old" ] && [ ! -L "$old" ]; then
        # Absent only when the nearest directory above it that exists can be
        # read: otherwise the path could not be looked at.
        parent="''${old%/*}"
        while [ -n "$parent" ] && [ ! -e "$parent" ]; do
          parent="''${parent%/*}"
        done
        if [ -z "$parent" ] || { [ -d "$parent" ] && [ -r "$parent" ] && [ -x "$parent" ]; }; then
          echo changed
        else
          echo "error: $parent cannot be read"
        fi
        return 0
      fi
      rc=0
      ${cmp} -s "$old" "$new" || rc=$?
      case "$rc" in
        0) echo unchanged ;;
        1) echo changed ;;
        *) echo "error: cmp exited $rc: $(${cmp} "$old" "$new" 2>&1 >/dev/null || true)" ;;
      esac
    }

    # <marker> <invocation> <reason>
    # A marker that cannot be written fails the activation (return 1, and the
    # activation script's set -e): a reload that was not applied and left no
    # marker would read as applied to a readiness check. This failure is kept
    # fatal on purpose (khdb, o80u).
    herdrSessionNotLoaded() {
      if [[ -v DRY_RUN ]]; then
        echo "would write $1: $3"
        return 0
      fi
      if ! { mkdir -p "''${1%/*}" && printf 'generation=%s\ninvocation=%s\nreason=%s\n' "$newGenPath" "$2" "''${3//$'\n'/ }" > "$1"; }; then
        errorEcho "Herdr session: could not write the not-loaded marker $1 ($3); failing the activation so that this does not read as loaded"
        return 1
      fi
    }

    # <marker>
    # A stale marker that cannot be removed fails the activation, and nothing
    # reports success before it is gone.
    herdrSessionLoaded() {
      if [ -e "$1" ] || [ -L "$1" ]; then
        if ! run rm -f "$1"; then
          errorEcho "Herdr session: could not remove the stale not-loaded marker $1; failing the activation"
          return 1
        fi
      fi
    }

    # <exit status> <stdout> <stderr>: prints one word:
    #   applied | partial | failed | refused: ... | malformed: ... | absent: ...
    # Only exit 0 with exactly one JSON document on stdout, an envelope with
    # an id and no error, result.type config_reload, a string status and an
    # array of strings diagnostics, counts as a reply. Herdr answers applied
    # only with no diagnostics, so an applied reply that carries any is read
    # as partial. stderr is never parsed: it is only reported.
    herdrSessionReloadStatus() {
      local rc="$1" out="$2" err="$3" status
      if [ "$rc" -ne 0 ]; then
        echo "refused: exit $rc: ''${err:-$out}"
        return 0
      fi
      if [ -z "$out" ]; then
        echo "absent: exit 0 and no reply"
        return 0
      fi
      if ! status="$(printf '%s' "$out" | ${jq} -er --slurp '
            (if length == 1 then .[0] else error("expected exactly one reply, got \(length)") end)
            | if type != "object" then error("the reply is not an object")
              elif has("error") then error("an error envelope")
              elif (.id | type) != "string" then error("the reply has no id")
              elif (.result | type) != "object" then error("the reply has no result object")
              elif .result.type != "config_reload" then error("the result is not a config_reload")
              elif (.result.status | type) != "string" then error("the status is not a string")
              elif (.result.diagnostics | type) != "array" then error("the diagnostics are not an array")
              elif (.result.diagnostics | all(type == "string")) | not then error("a diagnostic is not a string")
              elif .result.status == "applied" and (.result.diagnostics | length) > 0 then "partial"
              else .result.status end' 2>&1)"; then
        echo "malformed: $status"
        return 0
      fi
      case "$status" in
        applied | partial | failed) echo "$status" ;;
        *) echo "malformed: unknown status $status" ;;
      esac
    }

    # <name> <configuration root> <herdr> <marker> <the running InvocationID>
    # Tells the running server to reload and records the outcome. Returns 0
    # whatever Herdr answers; returns 1 only when the outcome cannot be
    # recorded.
    herdrSessionApplyReload() {
      local name="$1" root="$2" herdr="$3" marker="$4" now="$5"
      local output err errfile rc status
      echo "Herdr session $name: configuration changed; reloading its running server"
      rc=0
      errfile="$(mktemp 2>/dev/null)" || errfile=/dev/null
      output="$(env XDG_CONFIG_HOME="$root" "$herdr" --session "$name" server reload-config 2>"$errfile")" || rc=$?
      err="$(cat "$errfile" 2>/dev/null || true)"
      if [ "$errfile" != /dev/null ]; then
        rm -f "$errfile" || true
      fi
      status="$(herdrSessionReloadStatus "$rc" "$output" "$err")"
      if [ "$status" = applied ]; then
        herdrSessionLoaded "$marker" || return 1
        echo "Herdr session $name: reloaded"
      else
        # Reported, and the rest of the activation goes on; the marker
        # keeps the session from reading as ready.
        errorEcho "Herdr session $name: the reload was not applied ($status); its server may not hold this configuration: $output''${err:+ (stderr: $err)}"
        herdrSessionNotLoaded "$marker" "$now" "reload not applied ($status): $output''${err:+ (stderr: $err)}" || return 1
      fi
    }

    # <name> <unit> <configuration root> <herdr> <file under home-files>
    # <marker> <the server's InvocationID before reloadSystemd, or empty>
    herdrSessionReload() {
      local name="$1" unit="$2" root="$3" herdr="$4" file="$5" marker="$6" before="$7"
      local change now=""
      change="$(herdrSessionConfigurationChange "''${oldGenPath:+$oldGenPath/home-files/$file}" "$newGenPath/home-files/$file")"
      if ${systemctl} --user is-active --quiet "$unit.service"; then
        now="$(${systemctl} --user show --property=InvocationID --value "$unit.service")"
      fi
      case "$change" in
        error:*)
          errorEcho "Herdr session $name: its configuration could not be compared (''${change#error: }); no reload"
          herdrSessionNotLoaded "$marker" "$now" "comparison failed: ''${change#error: }" || return 1
          return 0
          ;;
      esac
      if [ -z "$now" ]; then
        verboseEcho "Herdr session $name: no server is running; it reads its configuration at start"
        herdrSessionLoaded "$marker" || return 1
      elif [ "$now" != "$before" ]; then
        verboseEcho "Herdr session $name: its server started anew in this activation; it read its configuration at start"
        herdrSessionLoaded "$marker" || return 1
      elif [ "$change" = unchanged ]; then
        verboseEcho "Herdr session $name: configuration unchanged, no reload"
        if [ -e "$marker" ]; then
          errorEcho "Herdr session $name: its server has still not loaded its configuration; see $marker"
        fi
      elif [[ -v DRY_RUN ]]; then
        run env XDG_CONFIG_HOME="$root" "$herdr" --session "$name" server reload-config
      else
        herdrSessionApplyReload "$name" "$root" "$herdr" "$marker" "$now" || return 1
      fi
    }
  '';
  absolute = lib.types.strMatching "/.+";
  session =
    { name, config, ... }:
    {
      options = {
        package = lib.mkOption {
          type = lib.types.package;
          description = "The Herdr whose bin/herdr serves the session, and which its Flow Nexus finds first on PATH.";
        };
        roots = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
          description = "The isolated root set (criomosHome.isolatedRoots) whose HOME, state and runtime roots and PATH the server runs under: those of the Flow Nexus driving it, so its panes share them. Null runs it in the user manager's own environment, with the PATH criomosHome.herdr.servicePath.";
        };
        pathPrefix = lib.mkOption {
          type = lib.types.listOf absolute;
          default = [ ];
          description = "Directories put before the server's PATH (its root set's, or criomosHome.herdr.servicePath), on this server alone and so on its panes: a harness executable the session selects. Every other unit keeps its own PATH.";
        };
        configRoot = lib.mkOption {
          type = lib.types.nullOr absolute;
          default = null;
          description = "The server's XDG_CONFIG_HOME, where its session's sockets lie: the HerdrConfigRoot of the Flow Nexus driving it, and no root set's configuration home. Required in an isolated root set; in the user manager's environment it replaces XDG_CONFIG_HOME alone. Null sets none: the server reads the user's own configuration home, and the shared herdr/config.toml Home declares (herdr.nix).";
        };
        configText = lib.mkOption {
          type = lib.types.nullOr lib.types.lines;
          default = null;
          description = "The session's Herdr configuration, written at <configRoot>/herdr/config.toml; a change reloads its running server live. A reload that is refused, failed or partial, or a comparison of the generations' files that failed, is reported without failing the activation and leaves configNotLoadedMarker, naming the generation, the server's invocation and the reason; a successful reload, a server started anew by the activation or a server no longer running removes it, and an unchanged file leaves it. Null writes none here. Requires a configuration root under the user's home.";
        };
        configNotLoadedMarker = lib.mkOption {
          type = lib.types.str;
          readOnly = true;
          default = "${stateHome}/herdr-sessions/${name}/config-not-loaded";
          description = "Present while the session's running server may not hold the configuration (configText) of the current generation: written when an activation's reload is refused, failed or partial, or its comparison of the generations' files failed, with lines generation=, invocation= (the server's InvocationID) and reason=. Removed by a successful reload, and when the activation finds the server started anew or no longer running. A readiness check reads the session as not green while the marker names the running invocation.";
        };
        keepOld = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Whether an activation leaves the running server, and so every pane, as it is (X-SwitchMethod=keep-old): a changed unit then takes effect at the server's next start, and no activation restarts it.";
        };
        userManagerUnit = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Whether the user manager holds the server as a unit. Off, the session keeps every file it reads but no unit: its server is started elsewhere, and no activation or dependency starts a second one.";
        };
        unit = lib.mkOption {
          type = lib.types.str;
          readOnly = true;
          default = "herdr-${name}";
          description = "The server's unit.";
        };
        socket = lib.mkOption {
          type = lib.types.str;
          readOnly = true;
          default = "${
            if config.configRoot == null then userConfigHome else config.configRoot
          }/herdr/sessions/${name}/herdr.sock";
          description = "The session's API socket, where the stock Herdr places it.";
        };
      };
    };
in
{
  imports = [ ./owned-directories.nix ];

  # The activation's own reload functions, for the check that runs them
  # against stub Herdr replies (checks/herdr-session-reload).
  options.criomosHome.herdrSessionsReloadFunctions = lib.mkOption {
    type = lib.types.lines;
    readOnly = true;
    default = reloadFunctions;
    description = "The shell functions the activation sources to reload a session's server; read by checks/herdr-session-reload, which runs these and no copy.";
  };

  options.criomosHome.herdrSessions = lib.mkOption {
    type = lib.types.attrsOf (lib.types.submodule session);
    default = { };
    description = "Dedicated Herdr servers, one per named session.";
  };

  config = lib.mkIf (sizeAtLeast "Min" && cfg != { }) {
    assertions = lib.concatLists (
      lib.mapAttrsToList (name: server: [
        {
          assertion =
            builtins.match "[A-Za-z0-9._-]+" name != null && name != "default" && name != "." && name != "..";
          message = "criomosHome.herdrSessions.${name}: a session is named by ASCII letters, digits, '.', '_' and '-', and is not the default session.";
        }
        {
          assertion = server.roots == null || rootSets ? ${server.roots};
          message = "criomosHome.herdrSessions.${name}.roots ${toString server.roots} is not one of criomosHome.isolatedRoots.";
        }
        {
          assertion = server.roots == null || server.configRoot != null;
          message = "criomosHome.herdrSessions.${name}: a session in an isolated root set has a configuration root of its own.";
        }
        {
          assertion = server.configText == null || (server.configRoot != null && lib.hasPrefix "${home}/" server.configRoot);
          message = "criomosHome.herdrSessions.${name}.configText: a session's configuration is written under its own configuration root, inside the user's home.";
        }
        {
          assertion = server.configRoot == null || lib.all (set: set.configHome != server.configRoot) (lib.attrValues rootSets);
          message = "criomosHome.herdrSessions.${name}.configRoot ${server.configRoot} is an isolated root set's configuration home; a session's root is its own.";
        }
      ]) cfg
    );

    criomosHome.ownedDirectories.absolute = map (server: server.configRoot) isolatedSessions;

    home.file = lib.mapAttrs' (
      name: server: lib.nameValuePair (configPath server) { text = server.configText; }
    ) configuredSessions;

    # Before units are reloaded: which invocation of each reloadable session's
    # server is running, if any.
    home.activation.herdrSessionsInvocations = lib.mkIf (reloadedSessions != [ ]) (
      lib.hm.dag.entryBetween [ "reloadSystemd" ] [ "writeBoundary" ] (
        lib.concatMapStrings (session: ''
          ${invocationVariable session}=""
          if ${systemctl} --user is-active --quiet ${session.server.unit}.service; then
            ${invocationVariable session}="$(${systemctl} --user show --property=InvocationID --value ${session.server.unit}.service)"
          fi
        '') reloadedSessions
      )
    );

    # After units are reloaded: a changed configuration reaches a server that
    # was running before and still is, the same invocation, by a live reload.
    home.activation.herdrSessionsReload = lib.mkIf (reloadedSessions != [ ]) (
      lib.hm.dag.entryAfter [ "reloadSystemd" ] (
        reloadFunctions
        + lib.concatMapStrings (
          session:
          "herdrSessionReload "
          + lib.escapeShellArgs [
            session.name
            session.server.unit
            session.server.configRoot
            "${session.server.package}/bin/herdr"
            (configPath session.server)
            session.server.configNotLoadedMarker
          ]
          + " \"$"
          + invocationVariable session
          + "\"\n"
        ) reloadedSessions
        + ''
          unset -f herdrSessionConfigurationChange herdrSessionNotLoaded herdrSessionLoaded \
            herdrSessionReloadStatus herdrSessionApplyReload herdrSessionReload
        ''
      )
    );
    xdg.configFile = lib.mapAttrs' (
      name: server:
      lib.nameValuePair "user-tmpfiles.d/herdr-session-${name}.conf" {
        text = "d ${server.configRoot} 0700 - - -\n";
      }
    ) (lib.filterAttrs (name: server: server.configRoot != null) cfg);

    systemd.user.services = lib.mapAttrs' (
      name: server:
      let
        roots = rootSets.${server.roots};
        argv = [
          "${server.package}/bin/herdr"
          "--session"
          name
          "server"
        ];
      in
      lib.nameValuePair server.unit {
        Unit = {
          Description = "Herdr server, session ${name}";
          After = [ "systemd-tmpfiles-setup.service" ];
        } // lib.optionalAttrs server.keepOld {
          X-SwitchMethod = "keep-old";
        };
        Service = {
          Type = "exec";
          Restart = "no";
          KillMode = "control-group";
          Slice = "app.slice";
        }
        // (
          if server.roots == null then
            {
              WorkingDirectory = "%h";
              # A pane's shell is the user's (SHELL), an interactive zsh. Its
              # /etc/zshenv replaces PATH with NixOS's profile PATH unless
              # __NIXOS_SET_ENVIRONMENT_DONE is set, which the user manager holds
              # only once the graphical session has imported it. A server started
              # before that import would lose its pathPrefix in every pane, so a
              # server with a prefix states that its environment is set.
              Environment = [
                "PATH=${lib.concatStringsSep ":" (server.pathPrefix ++ [ config.criomosHome.herdr.servicePath ])}"
              ]
              ++ lib.optionals (server.pathPrefix != [ ]) [ "__NIXOS_SET_ENVIRONMENT_DONE=1" ]
              ++ lib.optionals (server.configRoot != null) [ "XDG_CONFIG_HOME=${server.configRoot}" ];
              ExecStart = lib.escapeShellArgs argv;
            }
          else
            {
              WorkingDirectory = roots.workingDirectory;
              ExecStart = isolatedCommand {
                variables =
                  roots.environment
                  // {
                    XDG_CONFIG_HOME = server.configRoot;
                  }
                  // lib.optionalAttrs (server.pathPrefix != [ ]) {
                    PATH = lib.concatStringsSep ":" (server.pathPrefix ++ roots.path);
                  };
                passed = roots.passed;
                inherit argv;
              };
            }
        );
        Install.WantedBy = [ "default.target" ];
      }
    ) (lib.filterAttrs (name: server: server.userManagerUnit) cfg);
  };
}
