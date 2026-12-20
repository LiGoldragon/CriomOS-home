{ pkgs, inputs, ... }:
let
  user = {
    name = "next-test";
    size = "Min";
    capabilities = [ "AgentStack" ];
    hasEnabled.agentStack = false;
  };
  configurationFor =
    user: extraModule:
    (inputs.home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      extraSpecialArgs = { inherit inputs user; };
      modules = [
        ../../modules/home/core-packages.nix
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
  sharedConfiguration = configurationFor (user // {
    capabilities = [ ];
    hasEnabled.agentStack = true;
  }) { };
  versions = configuration.criomosHome;
  current = versions.codexCurrent.server;
  services = configuration.systemd.user.services;
  sharedUnit = versions.codex01773.unit;
  nextSharedUnit = versions.codex01774.unit;
  retiredUnits = [
    "codex-remote-control-next-i6q2ban20b4h"
    "codex-app-server-0174"
    "codex-remote-control-next"
  ];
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
  approvedTarget = "/home/next-test/.codex-next-i6q2ban20b4h/auth.json";

in
# The old endpoints have no unit, client install, or home initialization.
assert builtins.attrNames services == [ sharedUnit nextSharedUnit ];
assert pkgs.lib.all (unit: !(builtins.hasAttr unit sharedServices)) retiredUnits;
assert !(versions ? codex0171) && !(versions ? codex0174);
assert !(configuration.home.activation ? mergeCodex0171PermissionDefaults);
assert !(configuration.home.activation ? mergeCodex0174PermissionDefaults);
assert !(configuration.home.activation ? mergeCodexNextStatusLine);
assert outsideCohort.systemd.user.services == { };
assert !(outsideCohort.home.file ? ".local/bin/codex-next");
assert versions.codex01773.version == "0.177.3" && versions.codex01773.package.version == "0.177.3";
assert versions.codex01773.unit == "codex-app-server-01773";
assert versions.codex01773.homeDirectory == "/home/next-test/.codex-01773";
assert versions.codex01773.socket == "/home/next-test/.codex-01773/app-server-control/app-server-control.sock";
assert services.${versions.codex01773.unit}.Unit.ConditionPathExists == "/home/next-test/.codex-01773/auth.json";
assert builtins.head services.${versions.codex01773.unit}.Service.ExecStart
  == "${versions.codex01773.package}/bin/codex app-server --remote-control --listen unix://${versions.codex01773.socket}";
# Only the opted shared lane gets the guard. All unit fields besides its preflight are unchanged.
assert pkgs.lib.hasSuffix "/bin/codex-next-auth-readiness ${versions.codex01773.homeDirectory}" (execPre ordinarySideLane);
assert pkgs.stdenv.hostPlatform.system != "x86_64-linux" || (
  pkgs.lib.hasSuffix "/bin/codex-shared-auth-readiness ${versions.codex01773.homeDirectory} ${approvedTarget}" (execPre linkedSideLane)
  && pkgs.lib.hasSuffix "/bin/codex-shared-auth-readiness ${versions.codex01774.homeDirectory} ${approvedTarget}" (execPre sharedServices.${nextSharedUnit})
);
assert (linkedSideLane.Install.WantedBy or [ ]) == [ ];
assert sharedConfiguration.xdg.configFile."systemd/user/default.target.d/${sharedUnit}.conf".text
  == "[Unit]\nWants=${sharedUnit}.service\n";
assert !(sharedConfiguration.xdg.configFile ? "systemd/user/default.target.d/${nextSharedUnit}.conf");
assert (sharedServices.${nextSharedUnit}.Install.WantedBy or [ ]) == [ ];
assert linkedSideLane == (ordinarySideLane // {
  Service = ordinarySideLane.Service // { inherit (linkedSideLane.Service) ExecStartPre; };
});
assert builtins.removeAttrs sharedServices [ sharedUnit nextSharedUnit ] == builtins.removeAttrs services [ sharedUnit nextSharedUnit ];
assert !(versions ? codex01773Shellfree);
assert !(services ? codex-shellfree-01773);
assert !(services ? codex-shellfree);
assert !(configuration.home.activation ? mergeCodex01773ShellfreePermissionDefaults);
assert current.version == "0.177.3";
assert configuration.home.file.".local/bin/codex-next".source == current.remoteClientExecutable;
assert sharedConfiguration.home.file.".local/bin/codex-next".source == current.remoteClientExecutable;
assert pkgs.lib.hasInfix "--file \"${versions.codex01773.homeDirectory}/config.toml\""
  configuration.home.activation.mergeCodex01773PermissionDefaults.data;
pkgs.runCommand "codex-next-contract" { } ''
  test -x ${current.remoteClientExecutable}
  test -x ${current.clientExecutable}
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
  touch "$out"
''
