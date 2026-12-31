{ flake, inputs, ... }:

let
  # Flow 0.67.0 at its own place, v0670, the same way.
  flow0670 = if inputs ? "flow-0670" then [ ./profiles/min/flow-0670.nix ] else [ ];
  flowAgentStack = if inputs ? "flow-01042" then [ ./profiles/min/flow-agent-stack.nix ] else [ ];
in

# homeModules.default — top aggregate for the CriomOS home profile.
#
# Consumers (CriomOS userHomes.nix, or standalone
# `home-manager switch --flake`) include this module and pass via
# extraSpecialArgs:
#
#   { horizon, user, inputs, ... }
#
# - horizon: from the OS-supplied projection (the per-(cluster, node) view).
# - user:    one explicit entry from Horizon's users vector, selected by name
#            at the Home boundary.
# - inputs:  CriomOS-home's own flake inputs (niri-flake, noctalia,
#            stylix, etc.) — this aggregate forwards
#            them to inner modules that need them (e.g. niri-flake's
#            home module).

{
  config,
  lib,
  horizon ? null,
  user ? null,
  inputs ? null,
  ...
}:
{
  # Note: stylix.homeModules.stylix + niri-flake.homeModules.config +
  # noctalia.homeModules.default are imported by the wrapper in
  # CriomOS-home/flake.nix's `homeModules.default`. `inputs` here is
  # CriomOS-home's own flake inputs (the wrapper overrides
  # _module.args.inputs).
  imports = [
    ./unison.nix
    ./returned.nix
    # Cargo on the builder, run from here in the synchronized tree.
    ./builder-cargo.nix
    ./core-packages.nix
    ./text-scale.nix
    ./visual-theme.nix
    ./pulse-microphone-volume.nix
    ./desktop-database.nix
    ./base.nix
    # Activation keeps gcroots/current-home on the live Home.
    ./current-home-link.nix
    ./profiles/min
    ./profiles/min/sound-recorder.nix
    ./profiles/min/claude-agent-acp.nix
    ./profiles/min/usage-read.nix
    ./profiles/min/buzz.nix
    ./profiles/min/codex-plain.nix
    # The Codex app-servers, by version, and the current one.
    ./profiles/min/codex-current.nix
    ./profiles/min/codex-remote-control.nix
    ./profiles/min/browser-control.nix
    ./profiles/min/opencode-harness.nix
    ./profiles/min/field-luna-heartbeat.nix
    # The Operator beat and outside watcher timers, declared from hand-made units.
    ./profiles/min/zoekt-index.nix
    # Field monitors: declared from the hand-made units, each off unless enabled.
    ./profiles/min/field-monitoring.nix
    ./profiles/min/codex-artifact-gateway.nix
    # Sibling .nix files in profiles/min/ are individual HM modules, not
    # imported transitively by the directory import (Nix only auto-loads
    # default.nix). Archive's homeModule/default.nix listed each one
    # explicitly; the new-criomos rewrite missed the carry-over, so
    # niri.nix + sfwbar.nix sat as orphans on disk and were silently
    # skipped — the niri keybinds, criomos-lock-{session,listener}
    # services, and the noctalia bar widget config never made it into
    # the home-manager generation. Re-introducing them as explicit
    # imports.
    ./profiles/min/niri.nix
    ./profiles/min/niri-desktop-layout.nix
    # Terminal scopes survive a kernel OOM kill of one of their processes.
    ./profiles/min/terminal-scopes.nix
    ./profiles/min/ui-priority.nix
    ./profiles/min/dictation.nix
    ./profiles/min/spirit.nix
    # Aggregator — supervises the local transcript/evidence recovery daemon
    # and installs wrappers with the same user-scoped configuration path.
    ./profiles/min/aggregator.nix
    # Orchestrate — supervises the multi-agent claim/coordination daemon
    # (systemd --user unit + pinned flake input).
    ./profiles/min/orchestrate.nix
    ./profiles/min/orchestrate-production.nix
    # llm with llm-anthropic: one Anthropic request per prompt, no retry.
    ./profiles/min/llm-anthropic.nix
    # Curriculum — the bare curriculum client, on the user's Curriculum
    # instance, whose context the skills below follow.
    ./profiles/min/curriculum.nix
    # The belief modules marked as skills, as harness skills.
    ./profiles/min/context-skills.nix
    # Harness — the user's own harness-daemon (systemd --user unit) and its
    # clients, from the same package revision as flow-id.
    ./profiles/min/harness.nix
    # The Nexus places, $XDG_RUNTIME_DIR/nexus/<place>/ and
    # ~/.local/state/nexus/<place>/: declared once, owned by no Nexus.
    ./profiles/min/nexus-places.nix
    ./profiles/min/codex-harness-nexus.nix
    # The Energy Nexus at its place.
    ./profiles/min/energy-nexus.nix
    # The Communication Nexus at its place: the machine reaching the living
    # over Matrix.
    ./profiles/min/communication-nexus.nix
    # What every Flow Nexus version shares; each version is its own unit.
    ./profiles/min/flow-agent-stack-enable.nix
    ./profiles/min/flow.nix
    ./profiles/min/flow-current.nix
    ./profiles/min/ended-archive.nix
    ./profiles/min/ended-archive-local.nix
    # The Flow Nexus through the translator, at next, beside the one at main.
    ./profiles/min/flow-nexus.nix
    ./profiles/min/flow-parallel.nix
    ./profiles/min/flow-parallel-local.nix
    # The book commands from makeshift-tools main, in ~/.local/bin.
    ./profiles/min/book-tools.nix
    # Logos Zero's input limits, ~/.config/nexus/logos-zero.datom (55.0.0 on).
    ./profiles/min/logos-zero-budget.nix
    ./profiles/min/logos-zero-budget-production.nix
    # Older generators still read the Ethos input limits.
    ./profiles/min/ethos-zero-budget.nix
    ./profiles/min/ethos-zero-budget-production.nix
    # Next Flow and next Message beside the stable pair, on their own
    # sockets and stores (the stable/next pattern, lib/stable-next-service.nix).
    ./profiles/min/flow-message-next.nix
    # Chroma — visual-state daemon (theme + warmth + brightness).
    # Replaces darkman + nightshift + the brightness shell wrapper.
    # Per-user systemd unit + apply script + default config.nota.
    ./profiles/min/chroma.nix
    # Libnewt widgets use terminal defaults and live terminal palette slots,
    # so Chroma also recolours already-open nmtui sessions.
    ./profiles/min/nmtui-theme.nix
    # Despite the filename, this configures programs.noctalia
    # (bar widgets, idle timer, lock timeout). Without it the user
    # gets noctalia's upstream defaults.
    ./profiles/min/sfwbar.nix
    ./profiles/min/battery-warning.nix
    ./profiles/min/active-network.nix
    ./profiles/min/bitwarden.nix
    ./profiles/med
    ./profiles/med/tonearm.nix
    ./profiles/med/cli-tools.nix
    ./profiles/med/emacs.nix
    # NOT importing ./profiles/med/element.nix here — that file declares
    # `systemd.services.nginx-element` (system-level, not user). It belongs
    # in a CriomOS NixOS module, not in this home-manager aggregate.
    # Archive carried it as an orphan file too; left alone for now.
    ./profiles/med/qutebrowser.nix
    ./profiles/max
    # browser-use, wired to the local Gemma 4 vision model. Large-tier,
    # alongside Chrome — a sibling module, not imported by ./profiles/max.
    ./profiles/max/browser-use.nix
    ./neovim/neovim
  ]
  ++ flow0670 ++ flowAgentStack;

  config = {
    # The writer keeps the ownership record the source cutover began, and
    # accepts its hand-cut preimage once, by the approved receipt. Where no
    # record exists the writer starts an empty one and the receipt is unused.
    criomosHome.contextSkills = {
      ownership = "${config.xdg.stateHome}/context-skills-source-cutover/owned.json";
      preimageMigration = {
        receipt = ../../lib/context-skills/preimage-receipt.json;
        sha256 = "030825e17110aa3d61ababdc222f770cef34a5de06b80cd32b1adb50af8e4b1b";
      };
    };
  };
}
