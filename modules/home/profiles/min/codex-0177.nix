# The shared-only 0.177.0 candidate stages its own home, socket and client.
# Neither existing pointer selects it; the separate restricted declaration
# is not imported. Its own login is required before the server may start.
{
  imports = [
    (import ./codex-app-server.nix {
      version = "0.177.0";
      slug = "0177";
      managedSettings = builtins.fromJSON (builtins.readFile ./codex-0177-shared.json);
    })
  ];
}
