# The shared-only lane has its own home, socket and client. Its declared
# cohort may share only the explicitly named companion login.
# Its store-only installer does not select it as a pointer target.
{ config, lib, user, ... }:
let
  declaration = builtins.fromJSON (builtins.readFile ./codex-01773-shared.json);
in
{
  imports = [
    (import ./codex-app-server.nix {
      inherit (declaration) version slug managedSettings sharedAuthLink install;
    })
  ];

  config.criomosHome."codex${declaration.slug}".enable = lib.mkDefault (
    config.criomosHome.codexNextCandidate.enable
    && lib.elem declaration.sharedAuthLink.capability (user.capabilities or [ ])
  );
}
