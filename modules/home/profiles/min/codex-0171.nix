# Codex 0.171.0: the app-server Flow's Codex seats run on (codex-current.nix,
# flowSeat), declared before versions were named by slug. It keeps the
# identity it runs under on x86_64-linux, i6q2ban20b4h, from the derivation
# it was first built as: unit codex-remote-control-next-i6q2ban20b4h, home
# ~/.codex-next-i6q2ban20b4h, socket
# ~/.codex-next-i6q2ban20b4h/app-server-control/app-server-control.sock,
# whatever later becomes of the derivation (a nixpkgs update), so no
# activation removes the running unit.
{
  imports = [
    (import ./codex-app-server.nix {
      version = "0.171.0";
      slug = "0171";
      legacyIdentity.x86_64-linux = "i6q2ban20b4h";
    })
  ];
}
