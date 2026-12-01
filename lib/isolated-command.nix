# A unit command that runs its program under env -i: the program sees the
# variables named here and nothing of the user manager's environment. A name
# in `passed` is copied from the unit's own environment by systemd's ${NAME}
# expansion: NOTIFY_SOCKET, for a Type=notify unit whose program announces
# its readiness. `%t` in a value is the user's runtime directory, expanded by
# systemd.
{ lib, pkgs }:
{
  variables,
  passed ? [ ],
  argv,
}:
lib.concatStringsSep " " (
  [
    "${pkgs.coreutils}/bin/env"
    "-i"
  ]
  ++ map (name: "${name}=\${${name}}") passed
  ++ lib.mapAttrsToList (name: value: "${name}=${value}") variables
  ++ argv
)
