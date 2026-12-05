# Codex 0.174.0, with its own home, ~/.codex-0174, and its own login: its
# app-server, codex-app-server-0174, starts once that login has written
# ~/.codex-0174/auth.json (`codex-0174-flow-client login`).
{
  imports = [
    (import ./codex-app-server.nix {
      version = "0.174.0";
      slug = "0174";
    })
  ];
}
