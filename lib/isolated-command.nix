# A unit command that runs its program under env -i: the program sees the
# variables named here and nothing of the user manager's environment. A name
# in `passed` is copied from the unit's own environment by systemd's ${NAME}
# expansion: NOTIFY_SOCKET, for a Type=notify unit whose program announces
# its readiness. `%t` in a value is the user's runtime directory, expanded by
# systemd. `retainAs` separately copies optional variables under private
# names before clearing the environment; unlike systemd expansion, it
# distinguishes a missing variable from a present empty one. Bash -p
# prevents the capture launcher from sourcing ambient BASH_ENV.
{ lib, pkgs }:
{
  variables,
  passed ? [ ],
  retainAs ? { },
  argv,
}:
let
  env = "${pkgs.coreutils}/bin/env";
  capture = pkgs.writeShellScript "isolated-command" ''
    saved=()
    ${lib.concatStringsSep "\n" (
      lib.mapAttrsToList (source: target: ''
        name=${lib.escapeShellArg source}
        if [[ -v $name ]]; then
          saved+=(${lib.escapeShellArg target}="''${!name}")
        fi
      '') retainAs
    )}
    exec ${env} -i "''${saved[@]}" "$@"
  '';
in
lib.concatStringsSep " " (
  (
    if retainAs == { } then
      [
        env
        "-i"
      ]
    else
      [
        "${pkgs.bash}/bin/bash"
        "-p"
        (toString capture)
      ]
  )
  ++ map (name: "${name}=\${${name}}") passed
  ++ lib.mapAttrsToList (name: value: "${name}=${value}") variables
  ++ argv
)
