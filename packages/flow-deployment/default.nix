{
  pkgs,
  inputs,
  runtime ? inputs.flow.packages.${pkgs.stdenv.hostPlatform.system}.default,
  stateDirectory ? "flow",
  solModel ? "gpt-6.1-sol",
  ...
}:
let
  message = inputs.message.packages.${pkgs.stdenv.hostPlatform.system}.default;
  # Reuse the immutable Home declarations for client executable and home.
  # This evaluation builds no service and activates no harness environment.
  user = {
    name = "li";
    size = "Min";
  };
  clientConfiguration =
    (inputs.home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      extraSpecialArgs = { inherit inputs user; };
      modules = [
        ../../modules/home/core-packages.nix
        ../../modules/home/profiles/min/codex-next.nix
        ../../modules/home/profiles/min/codex-next-candidate.nix
        ../../modules/home/profiles/min/herdr.nix
        {
          home.username = user.name;
          home.homeDirectory = "/home/li";
          home.stateVersion = "26.05";
        }
      ];
    }).config;
  stableClient = clientConfiguration.criomosHome.herdr.stableCodexClientPackage;
  nextClient = clientConfiguration.criomosHome.codexNextCandidate.clientPackage;
  nextHomeName = ".codex-next-${clientConfiguration.criomosHome.codexNextCandidate.hash}";
  models = "Configure.Models.[ { Primary Psyche claude-fable-5-1 } { Secondary Psyche claude-opus-5-5 } { Tertiary Psyche claude-sonnet-5-5 } { Quaternary Psyche claude-haiku-5-5 } { Primary Mind gpt-6-astra } { Secondary Mind ${solModel} } { Tertiary Mind gpt-6-luna } { Quaternary Mind gpt-6-luna } { Primary Field gpt-6-astra } { Secondary Field ${solModel} } { Tertiary Field gpt-6-luna } { Quaternary Field gpt-6-luna } ]";
  # The refresh threshold of each model a seat runs: past it a flow is given
  # no new message and is replaced as it goes idle. An OpenAI model's is
  # lower than a Claude model's.
  fableRefreshTokens = 280000;
  claudeRefreshTokens = 200000;
  openAiRefreshTokens = 150000;
  claudeModels = [
    "claude-fable-5-1"
    "claude-opus-5-5"
    "claude-sonnet-5-5"
    "claude-haiku-5-5"
  ];
  openAiModels = [
    "gpt-6-astra"
    "gpt-6.1-sol"
    "gpt-6-sol"
    "gpt-6-luna"
    "gpt-5.6-sol"
    "gpt-5.6-luna"
  ];
  thresholds = "Configure.Thresholds.[ ${
    builtins.concatStringsSep " " (
      map (model: "{ ${model} ${
        toString (if model == "claude-fable-5-1" then fableRefreshTokens else claudeRefreshTokens)
      } }") claudeModels
      ++ map (model: "{ ${model} ${toString openAiRefreshTokens} }") openAiModels
    )
  } ]";
  # The seat Flow gives the investigation of a flow that compacted while it
  # kept working; it is launched from its Metaflows declaration.
  investigationSeat = "Psyche compaction Tertiary";
  investigation = "Configure.Investigation.{ ${investigationSeat} }";
  guard = pkgs.writeShellApplication {
    name = "refuse-second-flow-owner";
    runtimeInputs = [ pkgs.python3 ];
    text = ''
      ${pkgs.python3}/bin/python - <<'PY'
      import errno
      import os
      import socket
      import sys

      root = os.path.join(os.environ["XDG_RUNTIME_DIR"], "flow")
      owners = []
      for name in ("flow.sock", "flow-meta.sock"):
          path = os.path.join(root, name)
          connection = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
          try:
              connection.connect(path)
          except FileNotFoundError:
              pass
          except ConnectionRefusedError:
              pass
          except OSError as error:
              if error.errno not in (errno.ENOENT, errno.ECONNREFUSED):
                  print(f"refusing to start Flow: cannot establish that {path} is ownerless: {error}", file=sys.stderr)
                  sys.exit(1)
          else:
              owners.append(path)
          finally:
              connection.close()
      if owners:
          print("refusing to start a second Flow owner; accepted connection: " + ", ".join(owners), file=sys.stderr)
          sys.exit(1)
      PY
    '';
  };
  initialize = pkgs.writeShellApplication {
    name = "initialize-declared-flow";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.gawk
    ];
    text = ''
      state="$HOME/.local/state/${stateDirectory}"
      runtime_dir="''${XDG_RUNTIME_DIR:?}/flow"
      store="$state/flow.sema"
      mkdir -p "$state" "$runtime_dir"
      chmod 700 "$state" "$runtime_dir"
      start="{ $runtime_dir/flow.sock $runtime_dir/flow-meta.sock $store None }"
      configure_one() (
        local query="$1" child reply status
        ${runtime}/bin/flow-nexus --configure-only "$start" &
        child=$!
        trap 'kill "$child" 2>/dev/null || true' EXIT
        # A stale pathname is not readiness. Observe the listening socket
        # held by this exact child without consuming its one request.
        child_listens() {
          local inode fd target
          [ -S "$runtime_dir/flow-meta.sock" ] || return 1
          while IFS= read -r inode; do
            for fd in /proc/"$child"/fd/*; do
              target=$(readlink "$fd" 2>/dev/null) || continue
              if [ "$target" = "socket:[$inode]" ]; then return 0; fi
            done
          done < <(awk -v socket="$runtime_dir/flow-meta.sock" \
            '$4 == "00010000" && $5 == "0001" && $6 == "01" && $8 == socket { print $7 }' \
            "/proc/$child/net/unix")
          return 1
        }
        for _attempt in $(seq 1 100); do
          if child_listens; then break; fi
          if ! kill -0 "$child" 2>/dev/null; then
            status=0
            wait "$child" || status=$?
            echo "Flow configuration child exited before socket readiness (status $status)" >&2
            if [ "$status" -eq 0 ]; then exit 1; else exit "$status"; fi
          fi
          sleep 0.05
        done
        child_listens
        reply=$(FLOW_META_SOCKET="$runtime_dir/flow-meta.sock" ${runtime}/bin/flow-meta "$query")
        case "$reply" in
          Configured.Replaced|Configured.Unchanged) printf '%s\n' "$reply" ;;
          *) printf 'Flow Nexus configuration refused: %s\n' "$reply" >&2; exit 1 ;;
        esac
        wait "$child"
        trap - EXIT
      )
      configure_one "Configure.Nexus.{ $HOME/primary { ${stableClient}/bin/codex-stable-flow-client $HOME/.codex-next $HOME/.codex-next/app-server-control/app-server-control.sock [ gpt-5.6-sol gpt-5.6-luna ] } { ${nextClient}/bin/codex-next-flow-client $HOME/${nextHomeName} $HOME/${nextHomeName}/app-server-control/app-server-control.sock [ gpt-6.1-sol gpt-6-sol gpt-6-luna gpt-6-astra ] } [ { Claude [ / «!» # ] [ esc esc ] [ enter ] } { Codex [ / «!» ] [ esc ] [] } ] [ Psyche ] $XDG_RUNTIME_DIR/message/message.sock ${message}/bin/message-nexus $XDG_RUNTIME_DIR/curriculum/curriculum.sock 60 }"
      configure_one '${models}'
      configure_one '${thresholds}'
      configure_one '${investigation}'
      # Live Metaflow declarations are seeded by the migration replay and are
      # durable configuration; a service restart never resets them.
      configure_one "Configure.SendServers.[ { ${clientConfiguration.criomosHome.codexNextCandidate.package}/bin/codex ${message}/bin/message-mcp-send } ]"
      queries=$(mktemp)
      trap 'rm -f "$queries"' EXIT
      ${pkgs.babashka}/bin/bb ${./leave-outs.clj} ${inputs.primary}/config/main-flow > "$queries"
      while IFS= read -r query; do configure_one "$query"; done < "$queries"
      rm -f "$queries"
      trap - EXIT
    '';
  };
  leaveOutDefaults = pkgs.writeShellApplication {
    name = "configure-declared-flow-leave-outs";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      queries=$(mktemp)
      trap 'rm -f "$queries"' EXIT
      ${pkgs.babashka}/bin/bb ${./leave-outs.clj} ${inputs.primary}/config/main-flow > "$queries"
      FLOW_META_SOCKET="''${XDG_RUNTIME_DIR:?}/flow/flow-meta.sock" \
        ${pkgs.bash}/bin/bash ${./apply-leave-outs.sh} ${runtime}/bin/flow-meta "$queries"
    '';
  };
  ready = pkgs.writeShellApplication {
    name = "wait-declared-flow-ready";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.gawk
    ];
    text = ''
      nexus_pid="''${MAINPID:?systemd main PID required}"
      runtime_dir="''${XDG_RUNTIME_DIR:?}/flow"
      owns_listener() {
        local socket="$1" inode fd target
        [ -S "$socket" ] || return 1
        while IFS= read -r inode; do
          for fd in /proc/"$nexus_pid"/fd/*; do
            target=$(readlink "$fd" 2>/dev/null) || continue
            if [ "$target" = "socket:[$inode]" ]; then return 0; fi
          done
        done < <(awk -v socket="$socket" \
          '$4 == "00010000" && $5 == "0001" && $6 == "01" && $8 == socket { print $7 }' \
          "/proc/$nexus_pid/net/unix")
        return 1
      }
      for _attempt in $(seq 1 300); do
        if ! kill -0 "$nexus_pid" 2>/dev/null; then
          echo "Flow main process exited before readiness" >&2
          exit 1
        fi
        if owns_listener "$runtime_dir/flow.sock" && owns_listener "$runtime_dir/flow-meta.sock"; then
          exit 0
        fi
        sleep 0.1
      done
      echo "Flow main process did not own both listeners before readiness timeout" >&2
      exit 1
    '';
  };
in
pkgs.runCommand "flow-deployment"
  {
    passthru = {
      inherit
        stateDirectory
        solModel
        models
        thresholds
        investigation
        investigationSeat
        runtime
        guard
        initialize
        ready
        leaveOutDefaults
        ;
    };
  }
  ''
    mkdir -p "$out/bin"
    for name in flow flow-meta flow-nexus flow-hook; do
      test -x "${runtime}/bin/$name"
      ln -s "${runtime}/bin/$name" "$out/bin/$name"
    done
  ''
