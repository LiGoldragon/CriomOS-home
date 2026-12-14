{ pkgs, inputs, ... }:
let
  user = {
    name = "next-test";
    size = "Min";
    capabilities = [ ];
  };
  configurationFor =
    user: extraModule:
    (inputs.home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      extraSpecialArgs = { inherit inputs user; };
      modules = [
        ../../modules/home/core-packages.nix
        ../../modules/home/profiles/min/codex-next.nix
        ../../modules/home/profiles/min/codex-current.nix
        extraModule
        {
          home.username = user.name;
          home.homeDirectory = "/home/${user.name}";
          home.stateVersion = "26.05";
        }
      ];
    }).config;
  outsideCohort = configurationFor user { };
  configuration = configurationFor user {
    criomosHome.codex01773.enable = true;
    criomosHome.codex01774.enable = true;
  };
  sharedConfiguration = configurationFor (user // { capabilities = [ "AgentStack" ]; }) { };
  service = configuration.systemd.user.services.codex-remote-control-next;
  # The legacy next server uses the serving release, not the bare launch
  # package. Check the package independently of its rendered ExecStart.
  package = pkgs.callPackage ../../owned-agents/codex-plain { };
  versions = configuration.criomosHome;
  current = versions.codexCurrent.server;
  seat = versions.codexAppServers.flowSeatServer;
  services = configuration.systemd.user.services;
  sharedUnit = versions.codex01773.unit;
  nextSharedUnit = versions.codex01774.unit;
  ordinarySideLane = services.${sharedUnit};
  sharedServices = sharedConfiguration.systemd.user.services;
  linkedSideLane = sharedServices.${sharedUnit};
  execPre = unit:
    let value = unit.Service.ExecStartPre;
    in if builtins.isList value then builtins.head value else value;
  command = unit:
    let
      line = execPre unit;
      executable = builtins.head (pkgs.lib.splitString " " line);
    in builtins.appendContext executable (builtins.getContext line);
  approvedTarget = "${versions.codex0171.homeDirectory}/auth.json";

in
# Each declared version has its own home, unit and socket, built from its
# own release; 0.171.0 keeps the names it runs under on x86_64-linux.
assert versions.codex0171.version == "0.171.0" && versions.codex0171.package.version == "0.171.0";
assert versions.codex0174.version == "0.174.0" && versions.codex0174.package.version == "0.174.0";
assert pkgs.stdenv.hostPlatform.system != "x86_64-linux" || (
  versions.codex0171.unit == "codex-remote-control-next-i6q2ban20b4h"
  && versions.codex0171.homeDirectory == "/home/next-test/.codex-next-i6q2ban20b4h"
  && versions.codex0171.socket == "/home/next-test/.codex-next-i6q2ban20b4h/app-server-control/app-server-control.sock");
assert versions.codex0174.unit == "codex-app-server-0174";
assert versions.codex0174.homeDirectory == "/home/next-test/.codex-0174";
assert services.${versions.codex0174.unit}.Unit.ConditionPathExists == "/home/next-test/.codex-0174/auth.json";
assert !(services.${versions.codex0171.unit}.Unit ? ConditionPathExists);
assert builtins.head services.${versions.codex0171.unit}.Service.ExecStart
  == "${versions.codex0171.package}/bin/codex app-server --remote-control --listen unix://${versions.codex0171.socket}";
# Only the new shared 0.177.3 endpoint is staged, never a pointer target.
assert versions.codex01773.version == "0.177.3" && versions.codex01773.package.version == "0.177.3";
assert versions.codex01773.unit == "codex-app-server-01773";
assert versions.codex01773.homeDirectory == "/home/next-test/.codex-01773";
assert versions.codex01773.socket == "/home/next-test/.codex-01773/app-server-control/app-server-control.sock";
assert services.${versions.codex01773.unit}.Unit.ConditionPathExists == "/home/next-test/.codex-01773/auth.json";
assert builtins.head services.${versions.codex01773.unit}.Service.ExecStart
  == "${versions.codex01773.package}/bin/codex app-server --remote-control --listen unix://${versions.codex01773.socket}";
# Only the opted shared lane gets the guard. All unit fields besides its preflight are unchanged.
assert pkgs.lib.hasSuffix "/bin/codex-next-auth-readiness ${versions.codex01773.homeDirectory}" (execPre ordinarySideLane);
assert pkgs.lib.hasSuffix "/bin/codex-shared-auth-readiness ${versions.codex01773.homeDirectory} ${approvedTarget}" (execPre linkedSideLane);
assert linkedSideLane == (ordinarySideLane // {
  Service = ordinarySideLane.Service // { inherit (linkedSideLane.Service) ExecStartPre; };
});
assert builtins.removeAttrs sharedServices [ sharedUnit nextSharedUnit ] == builtins.removeAttrs services [ sharedUnit nextSharedUnit ];
assert !(versions ? codex01773Shellfree);
assert !(services ? codex-shellfree-01773);
assert !(services ? codex-shellfree);
assert !(configuration.home.activation ? mergeCodex01773ShellfreePermissionDefaults);
assert current.version == "0.174.0" && seat.version == "0.171.0";
assert configuration.criomos.corePackages.codexNextServer == package;
assert configuration.home.file.".local/bin/codex-next".source == current.remoteClientExecutable;
assert pkgs.lib.hasInfix "--file \"${versions.codex0171.homeDirectory}/config.toml\""
  configuration.home.activation.mergeCodex0171PermissionDefaults.data;
assert pkgs.lib.hasInfix "--file \"${versions.codex0174.homeDirectory}/config.toml\""
  configuration.home.activation.mergeCodex0174PermissionDefaults.data;
assert pkgs.lib.hasInfix "--file \"${versions.codex01773.homeDirectory}/config.toml\""
  configuration.home.activation.mergeCodex01773PermissionDefaults.data;
assert pkgs.lib.hasInfix "/home/next-test/.codex-next/config.toml"
  configuration.home.activation.mergeCodexNextStatusLine.data;
assert service.Service.Environment == [ "CODEX_HOME=/home/next-test/.codex-next" ];
assert service.Service.LimitNOFILE == 524288;
assert service.Unit.Conflicts == [ "codex-remote-control-next-recovery.service" ];
assert service.Unit.After == [ "codex-remote-control-next-recovery.service" ];
assert service.Unit.StartLimitIntervalSec == 60;
assert service.Unit.StartLimitBurst == 5;
assert service.Service.KillMode == "process";
assert service.Service.Restart == "no";
assert service.Service.UMask == "0077";
assert !(configuration.systemd.user.services ? codex-remote-control);
assert
  builtins.head service.Service.ExecStart
  == "${package}/bin/codex app-server --remote-control --listen unix:///home/next-test/.codex-next/app-server-control/app-server-control.sock";
pkgs.runCommand "codex-next-contract" { } ''
  declared="$(grep -o '/nix/store/[^ ]*hexis-declared.json' <<'DECLARED'
${configuration.home.activation.mergeCodex0171PermissionDefaults.data}
DECLARED
)"
  ${pkgs.jq}/bin/jq -e '
    .approval_policy == "never" and .sandbox_mode == "danger-full-access"
    and .tui.status_line[0:2] == ["context-used", "context-window-size"]
  ' "$declared"
  ${package}/bin/codex --version > "$out"
  test "$(cat "$out")" = "codex-cli ${package.version}"
  test -x ${current.remoteClientExecutable}
  test -x ${seat.clientExecutable}
  test "$(${versions.codex0171.package}/bin/codex --version)" = "codex-cli 0.171.0"
  test "$(${versions.codex0174.package}/bin/codex --version)" = "codex-cli 0.174.0"
  test "$(${versions.codex01773.package}/bin/codex --version)" = "codex-cli 0.177.3"
  test -x ${versions.codex01773.remoteClientExecutable}
  test -x ${versions.codex01773.clientExecutable}
  test "$(${versions.codex01774.package}/bin/codex --version)" = "codex-cli 0.177.4"
  test -x ${versions.codex01774.remoteClientExecutable}
  test -x ${versions.codex01774.clientExecutable}
  shared="$(grep -o '/nix/store/[^ ]*hexis-declared.json' <<'DECLARED'
${configuration.home.activation.mergeCodex01773PermissionDefaults.data}
DECLARED
)"
  ${pkgs.jq}/bin/jq -e '
    .approval_policy == "never" and .sandbox_mode == "danger-full-access"
    and .features.apps == false
    and .["$hexis"].modes["/features/apps"] == "always"
    and .tui.status_line[0:2] == ["context-used", "context-window-size"]
  ' "$shared"
  test -x ${package}/bin/codex-code-mode-host

  # All fixtures are empty files; these are metadata-only checks, not logins.
  scratch="$(mktemp -d)"
  home="$scratch/lane"
  shared_home="$scratch/companion"
  mkdir "$home" "$shared_home"
  auth="$home/auth.json"
  target="$shared_home/auth.json"
  shared=${command linkedSideLane}
  ordinary=${command ordinarySideLane}
  refuse() {
    if "$@" 2>"$scratch/refusal"; then
      echo "readiness accepted an invalid synthetic fixture" >&2
      exit 1
    fi
  }
  : > "$target"
  chmod 600 "$target"
  ln -s "$target" "$auth"
  "$shared" "$home" "$target"
  refuse "$ordinary" "$home"
  unlink "$auth"
  : > "$auth"
  chmod 600 "$auth"
  "$ordinary" "$home"
  refuse "$shared" "$home" "$target"
  unlink "$auth"

  : > "$target.wrong"
  chmod 600 "$target.wrong"
  ln -s "$target.wrong" "$auth"
  refuse "$shared" "$home" "$target"
  unlink "$auth"
  ln -s "../companion/auth.json" "$auth"
  refuse "$shared" "$home" "$target"
  unlink "$auth"
  ln -s "$target"$'\n' "$auth"
  refuse "$shared" "$home" "$target"
  unlink "$auth"
  ln -s "$target" "$auth"

  chmod 640 "$target"
  refuse "$shared" "$home" "$target"
  chmod 600 "$target"
  ln "$target" "$shared_home/second-link"
  refuse "$shared" "$home" "$target"
  unlink "$shared_home/second-link"
  unlink "$target"
  refuse "$shared" "$home" "$target"
  mkdir "$target"
  refuse "$shared" "$home" "$target"
  rmdir "$target"
  mkfifo "$target"
  refuse "$shared" "$home" "$target"
  unlink "$target"

  : > "$target"
  chmod 600 "$target"
  ln -s "$shared_home" "$scratch/alias"
  alias_target="$scratch/alias/auth.json"
  unlink "$auth"
  ln -s "$alias_target" "$auth"
  refuse "$shared" "$home" "$alias_target"
''
