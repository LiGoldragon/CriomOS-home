# The shared-only lane has its own login, home, socket and client.
# Its store-only installer does not select it as a pointer target.
let
  declaration = builtins.fromJSON (builtins.readFile ./codex-01773-shared.json);
in
{
  imports = [
    (import ./codex-app-server.nix {
      inherit (declaration) version slug managedSettings;
    })
  ];
}
