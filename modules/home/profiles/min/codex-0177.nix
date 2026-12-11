# Codex 0.177.0, beside the running versions, as two endpoints, each with
# its own home, socket and login, and neither a pointer's target:
# codex-app-server-0177 on ~/.codex-0177, the shared one, and
# codex-shellfree-0177 on ~/.local/state/nexus/main/codex-shellfree-0177,
# whose home declares no shell, no shell snapshot and no native spawn tools
# (codex-shellfree.json). Each starts once the living's login has written
# its auth.json (`codex-0177-flow-client login`,
# `codex-shellfree-0177-flow-client login`).
{
  imports = [
    (import ./codex-app-server.nix {
      version = "0.177.0";
      slug = "0177";
    })
    (import ./codex-app-server.nix {
      version = "0.177.0";
      slug = "0177";
      endpoint = builtins.fromJSON (builtins.readFile ./codex-shellfree.json);
    })
  ];
}
