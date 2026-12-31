{ pkgs, inputs, ... }:
let
  mk =
    node: synchronizations: homeDirectory:
    (inputs.home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      extraSpecialArgs = {
        horizon = {
          node = {
            name = node;
            behavesAs.edge = node == "master";
          };
          exNodes.replica.criomeDomainName = "replica.cluster.example";
        };
        user = {
          name = "example";
          inherit synchronizations;
        };
      };
      modules = [
        ../../modules/home/unison.nix
        {
          home.username = "example";
          home.homeDirectory = homeDirectory;
          home.stateVersion = "26.05";
        }
      ];
    }).config;
  synchronization = {
    master = "master";
    replica = "replica";
    tree = "code";
  };
  master = mk "master" [ synchronization ] "/home/example";
  replica = mk "replica" [ synchronization ] "/home/example";
  other = mk "other" [ synchronization ] "/home/example";
  invalidHomes = map (path: mk "master" [ synchronization ] path) [
    "/home/example "
    "/home/example\t"
    "/home/ex\rample"
    "/home/ex\nample"
  ];
  returned = master.systemd.user.services.criomos-returned;
  synchronizing = builtins.removeAttrs master.systemd.user.services [ "criomos-returned" ];
  serviceName = builtins.head (builtins.attrNames synchronizing);
  service = synchronizing.${serviceName};
  command = builtins.head service.Service.ExecStart;
  profileName = builtins.unsafeDiscardStringContext (
    builtins.elemAt (pkgs.lib.splitString " " command) 1
  );
  profile = master.home.file.".unison/${profileName}.prf".source;
in
assert builtins.length (builtins.attrNames synchronizing) == 1;
assert replica.systemd.user.services == { };
assert other.systemd.user.services == { };
assert builtins.elem master.criomos.unison.package master.home.packages;
assert !(builtins.elem master.criomos.unison.package replica.home.packages);
assert
  !(builtins.any (name: pkgs.lib.hasInfix "/.unison/" name || pkgs.lib.hasPrefix ".unison/" name) (
    builtins.attrNames replica.home.file
  ));
assert builtins.all (
  configuration: !(builtins.tryEval configuration.home.homeDirectory).success
) invalidHomes;
assert service.Service.Restart == "on-failure";
assert service.Service.Type == "notify";
# It is told when he is back at the screen; at a login, before it is started.
assert pkgs.lib.hasSuffix " try-reload-or-restart ${serviceName}.service" (
  toString returned.Service.ExecStart
);
assert returned.Install.WantedBy == [ "graphical-session.target" ];
assert builtins.elem "criomos-returned.service" service.Unit.After;
assert builtins.elem (toString profile) service.Unit.X-Restart-Triggers;
assert service.Unit.StartLimitBurst == 3;
assert service.Unit.StartLimitIntervalSec == 300;
assert service.Service.RestartPreventExitStatus == [ 77 ];
assert service.Install.WantedBy == [ "graphical-session.target" ];
assert builtins.elem "SSH_AUTH_SOCK=%t/gnupg/S.gpg-agent.ssh" service.Service.Environment;
pkgs.runCommand "unison-user-module-contract"
  {
    nativeBuildInputs = [
      pkgs.python3
      master.criomos.unison.package
    ];
  }
  ''
    set -eu
    grep -Fx 'root = /home/example/code' ${profile}
    grep -Fx 'root = ssh://example@replica.cluster.example//home/example/code' ${profile}
    grep -Fx 'repeat = watch' ${profile}
    grep -Fx 'batch = true' ${profile}
    grep -Fx 'prefer = /home/example/code' ${profile}
    grep -Fx 'times = false' ${profile}
    grep -Fx 'servercmd = /run/current-system/sw/bin/unison' ${profile}
    grep -F -- '-oBatchMode=yes' ${profile}
    grep -F -- '-oIdentityAgent=SSH_AUTH_SOCK' ${profile}
    grep -F -- '-oStrictHostKeyChecking=yes' ${profile}
    if grep -F -- '-oServerAlive' ${profile}; then
      echo 'Unison notice behavior must not change the SSH heartbeat' >&2
      exit 1
    fi
    grep -Fx 'ignore = Regex (.*/)?target(-[^/]*)?/.*' ${profile}
    grep -Fx 'nodeletionpartial = Name {target,target-*} -> /home/example/code' ${profile}
    grep -Fx 'nodeletionpartial = Name {target,target-*} -> ssh://example@replica.cluster.example//home/example/code' ${profile}
    if grep -Fx -e 'ignore = Name target' -e 'ignore = Name target-*' ${profile}; then
      echo 'Unison must not exclude source files by target basename' >&2
      exit 1
    fi
    grep -Fx 'ignore = Name result' ${profile}
    grep -Fx 'ignore = Name result-*' ${profile}
    grep -Fx 'ignore = Name .direnv' ${profile}
    if grep -Fx 'ignore = Path staging' ${profile}; then
      echo 'a root-level staging directory must sync by default' >&2
      exit 1
    fi
    export HOME="$TMPDIR/home"
    mkdir -p "$HOME"
    python3 ${./replicas.py} ${master.criomos.unison.package}/bin/unison ${profile} ${master.criomos.unison.sshPackage}/bin/ssh
    export HOME="$TMPDIR/endings"
    mkdir -p "$HOME"
    python3 ${./endings.py} '${command}' ${master.criomos.unison.package}/bin/unison
    touch "$out"
  ''
