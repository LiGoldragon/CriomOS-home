{ pkgs, inputs, ... }:
let
  user = {
    name = "next-test";
    size = "Min";
    capabilities = [ ];
  };
  configuration =
    (inputs.home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      extraSpecialArgs = { inherit inputs user; };
      modules = [
        ../../modules/home/core-packages.nix
        ../../modules/home/profiles/min/codex-next.nix
        ../../modules/home/profiles/min/codex-current.nix
        {
          home.username = user.name;
          home.homeDirectory = "/home/${user.name}";
          home.stateVersion = "26.05";
        }
      ];
    }).config;
  service = configuration.systemd.user.services.codex-remote-control-next;
  package = pkgs.callPackage ../../owned-agents/codex-next { };
  versions = configuration.criomosHome;
  current = versions.codexCurrent.server;
  seat = versions.codexAppServers.flowSeatServer;
  services = configuration.systemd.user.services;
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
# 0.177.0 is two endpoints beside them, each on its own home, socket and
# login, and neither is a pointer's target.
assert versions.codex0177.version == "0.177.0" && versions.codex0177.package.version == "0.177.0";
assert versions.codex0177Shellfree.package == versions.codex0177.package;
assert versions.codex0177.unit == "codex-app-server-0177";
assert versions.codex0177.homeDirectory == "/home/next-test/.codex-0177";
assert versions.codex0177.socket == "/home/next-test/.codex-0177/app-server-control/app-server-control.sock";
assert versions.codex0177Shellfree.unit == "codex-shellfree-0177";
assert versions.codex0177Shellfree.homeDirectory == "/home/next-test/.local/state/nexus/main/codex-shellfree-0177";
assert versions.codex0177Shellfree.socket
  == "/home/next-test/.local/state/nexus/main/codex-shellfree-0177/app-server-control/app-server-control.sock";
assert services.${versions.codex0177.unit}.Unit.ConditionPathExists == "/home/next-test/.codex-0177/auth.json";
assert services.${versions.codex0177Shellfree.unit}.Unit.ConditionPathExists
  == "/home/next-test/.local/state/nexus/main/codex-shellfree-0177/auth.json";
assert builtins.head services.${versions.codex0177Shellfree.unit}.Service.ExecStart
  == "${versions.codex0177.package}/bin/codex app-server --remote-control --listen unix://${versions.codex0177Shellfree.socket}";
assert !(services ? codex-shellfree);
assert current.version == "0.174.0" && seat.version == "0.171.0";
assert configuration.home.file.".local/bin/codex-next".source == current.remoteClientExecutable;
assert pkgs.lib.hasInfix "--file \"${versions.codex0171.homeDirectory}/config.toml\""
  configuration.home.activation.mergeCodex0171PermissionDefaults.data;
assert pkgs.lib.hasInfix "--file \"${versions.codex0174.homeDirectory}/config.toml\""
  configuration.home.activation.mergeCodex0174PermissionDefaults.data;
assert pkgs.lib.hasInfix "--file \"${versions.codex0177Shellfree.homeDirectory}/config.toml\""
  configuration.home.activation.mergeCodex0177ShellfreePermissionDefaults.data;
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
  test "$(${versions.codex0177.package}/bin/codex --version)" = "codex-cli 0.177.0"
  test -x ${versions.codex0177.remoteClientExecutable}
  test -x ${versions.codex0177Shellfree.remoteClientExecutable}
  test -x ${versions.codex0177Shellfree.clientExecutable}
  shellfree="$(grep -o '/nix/store/[^ ]*hexis-declared.json' <<'DECLARED'
${configuration.home.activation.mergeCodex0177ShellfreePermissionDefaults.data}
DECLARED
)"
  ${pkgs.jq}/bin/jq -e '
    .approval_policy == "never" and .sandbox_mode == "read-only"
    and .features.shell_tool == false and .features.shell_snapshot == false
    and .features.multi_agent == false
    and .features.multi_agent_v2.enabled == false
    and .features.multi_agent_v2.disable_native_tools == true
    and .projects["/home/next-test/primary"].trust_level == "trusted"
    and (has("tui") | not)
  ' "$shellfree"
  shared="$(grep -o '/nix/store/[^ ]*hexis-declared.json' <<'DECLARED'
${configuration.home.activation.mergeCodex0177PermissionDefaults.data}
DECLARED
)"
  ${pkgs.jq}/bin/jq -e '.approval_policy == "never" and .sandbox_mode == "danger-full-access"' "$shared"
  test -x ${package}/bin/codex-code-mode-host
''
