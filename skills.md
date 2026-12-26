# Skill — CriomOS-home

*Working effectively in the user-side Home Manager profile.*

---

## What this skill is for

Use this when changing the operator's home profile, desktop session,
Niri bindings, Noctalia status bar, user-scoped packages, or dictation
tooling.

CriomOS-home owns per-user configuration. System privileges, groups, kernel
modules, device rules, deployment, bootstrap, and activation authority belong
in CriomOS. Lojix is exclusively OS-owned: CriomOS-home consumes only the
generic projections supplied by CriomOS and neither depends on nor executes
Lojix.

---

## Start here

Read `AGENTS.md`, lore's `AGENTS.md`, CriomOS's `AGENTS.md`,
`ARCHITECTURE.md`, and `docs/ROADMAP.md` before editing. If working from
the primary workspace, also follow its `skills/autonomous-agent.md` and
claim the repo with the operator lock.

Use `bd list --status open` first. Reports are point-in-time records;
the current implementation lives in the modules and packages.

---

## Boundaries

This repo owns:

- `modules/home/` Home Manager modules and profile ladder.
- `packages/` user-scoped packages and patched upstream tools.
- Niri keybindings and Noctalia user configuration.
- User services such as `listener-nexus.service`.
- The canonical user-profile Rust toolchain:
  `packages/rust-toolchain/default.nix`.

This repo does not own:

- NixOS users, groups, udev, kernel modules, or `/dev/uinput`.
- Horizon schema or method computation.
- Emacs internals.
- Per-repo Rust build toolchains. Rust application repos may pin their
  own compiler for builds; the Home toolchain is for interactive agent
  work such as `cargo fmt`, `cargo clippy`, and editor integration.

Node names are not feature predicates in Home Manager either. Use them
only as rendered identity/display data. If a module needs to know whether
there is an AI provider, tailnet controller, or other cluster role, read
the projected Horizon role data or extend horizon-rs.

## Rust Toolchain

Use `packages.rust-toolchain` as the canonical profile Rust toolchain.
It comes from `inputs.rust-overlay` and is pinned by
`CriomOS-home/flake.lock`; do not install bare `pkgs.cargo`,
`pkgs.rustc`, or `pkgs.rustfmt` into profiles.

The package uses the minimal Rust profile plus explicit components:
`rust-src`, `rust-analyzer`, `rustfmt`, and `clippy`. That keeps profile
weight low while ensuring agents can run `cargo fmt`, `cargo clippy`,
and language-server tooling everywhere.

## Browser Automation

The min profile installs `packages/playwright-cli` with browser downloads
disabled. It is the deterministic shell surface for agent browser
automation. The package also exposes `playwright-chrome`, which reads the
Chrome browser-extension token from
`gopass:playwright.dev/mcp-extension-token` and sets the Chrome
executable path for NixOS.

Browser-use is a separate delegated browser-agent layer: it may attach to
Chrome through CDP, but do not model it as a wrapper around the Playwright
CLI.

## Google Workspace CLI

The min profile installs the no-MCP `gws` Google Workspace CLI through
`packages/gws`. The wrapper reads OAuth client identity from `gopass`
when the entries exist:

- `google-workspace/gws/client-id`
- `google-workspace/gws/client-secret`

`gws` owns its OAuth refresh credentials and token cache through its
native encrypted config under `${XDG_CONFIG_HOME:-$HOME/.config}/gws`.
Do not move those token files into Nix, Home Manager text, reports, or
public commits. If the credential storage shape changes, keep secret
bytes in `gopass` or the tool's encrypted runtime store, never in the
Nix store.

The local Pi package `pi-criomos` carries a `gws` skill so agents load
the no-MCP command rules before using Google account data. Google
Workspace account contents are private personal-affairs material:
assistant/counselor reports go to private report repositories, and
public repo files carry only mechanism and non-sensitive status.

---

## Dictation

The daily STT path is Listener. The owning files are
`modules/home/profiles/min/dictation.nix` and
`modules/home/profiles/min/sfwbar.nix`.

- `Mod+C` begins recording and `Mod+V` ends it. `Mod+Z` cancels
  without delivering text. `Mod+Alt+V` hands over the last recorded text
  again; it is an action, not a read-only probe.
- `listener-translator.service` and `listener-nexus.service` run in one
  place, `~/.local/state/nexus/listener`: the store, the sockets and the
  recordings are there. `listener-create` makes the store from
  `configuration.datom` where there is none; a store that is there is kept.
  In the place, `listener translator-meta 'Configuration'` reads the
  configuration and `listener translator-meta 'Configure.…'` changes it when
  authorized.
- `programs.datom` there holds the paste, copy, notify and key programs, told
  to the Translator at each start by its `tuning` socket. `words.datom` holds
  the words of its notices, read again for each one.
- The first configuration uses OpenAI Realtime Transcription, and `gopass`
  is the key program. `Pasted` delivers through `listener-paste` and dotool
  under Niri; a definite failure falls back to `wl-copy`. Focus may still
  change after the final check. `Copied` is the way to opt out of
  injection without opting out of clipboard delivery.
- Noctalia uses the ordinary `Subscribe` stream for recording and pending
  job status, and `Levels` for scrolling microphone bars. The bars are
  flat outside recording. No transcript is shown.
- Do not reintroduce Whisrs or the v0 Listener socket, transcript panel,
  environment overrides, or session-ID helpers.

Do not put API keys in Nix, system-wide environment, shell profiles, or
bar/widget scripts. If a change needs a paid STT call, ask first unless
the user explicitly authorized that call in the current task.

---

## Desktop survivability safety

Do not manage `session.slice` or other live graphical-session container slices
through Home Manager activation. Niri and core session services run beneath
`session.slice`; reconciling that unit during a live `UserEnvironment`
activation can terminate the compositor and log the user out. Prefer protected
transient scopes for specific recovery tools, and design broader resource policy
through a path that cannot stop the active session.

The `ui-priority.nix` module follows that rule. It installs
`criomos-ui-priority-apply`, `criomos-ui-priority-status`, and the oneshot
`criomos-ui-priority.service`. The apply command uses
`systemctl --user set-property --runtime` on specific UI services and transient
app scopes; it must not write persistent drop-ins for `session.slice` or restart
the compositor.

## Nix output redaction helpers

The base Home profile installs `redact-nix-store-paths`, a pipe filter that
replaces concrete `/nix/store/<hash>-...` paths with `/nix/store/<redacted>`.
Interactive zsh shells also define `with-nix-store-redaction`, which runs a
command with both stdout and stderr filtered through that command.

Use these helpers for human-facing build/evaluation/deploy logs instead of
rewriting ad-hoc `sed` redactors in every shell command. Keep store paths in
shell variables when the path itself is load-bearing.

## Verification

### CompleteHost propagation

CriomOS-home is a flake input of CriomOS. A pushed CriomOS-home
commit is not part of a `CompleteHost` deployment until CriomOS's
`flake.lock` pins `inputs.criomos-home` to that commit. `nix
--refresh` on the CriomOS flake refreshes CriomOS itself; it
does not override nested input pins.

When a CriomOS-home change is intended to ship through the OS deployment path,
push the CriomOS-home commit, run `nix flake update criomos-home` in CriomOS,
and update any top-level CriomOS input that the home flake follows and needs at
runtime. Commit and push CriomOS's `flake.lock`. The downstream lock bump is
part of the home change, not a separate optional cleanup.

For local checks that do not call paid APIs:

- `systemctl --user is-active listener-translator.service listener-nexus.service`
- In the place, `listener translator Jobs` or `listener translator Subscribe` for
  read-only job status.
- `listener translator-meta Configuration` for the effective persisted settings.
- Exercise delivery only in a fixture, unless a live action was explicitly
  authorized. Never use a real session or secret for a source check.

Build from pushed origin with `--refresh` before treating package changes
as verified. The activation plan must name any Listener restart or
Noctalia job; do not restart them or signal Niri from Code.

Do not submit, observe, bootstrap, or activate deployments from
CriomOS-home. Those actions belong to CriomOS and require OS-side authority.

For Niri settings, repo changes and builds are not live runtime state. After a
`UserEnvironment` activation reaches the expected profile state, the operator
may ask the running compositor to load the activated config with
`niri msg action load-config-file`. This IPC reload is an explicit operator
procedure, not a deploy-tool side effect, and it is not a process signal; SIGHUP
remains forbidden. Only test window rules, keybindings, or other Niri runtime
settings after both activation and reload have happened.

---

## See also

- CriomOS's `skills.md` for system-side boundaries.
- primary's `skills/stt-interpreter.md` for reading dictated prompts.
- primary's `skills/skill-editor.md` for editing this file.
- lore's `programming/push-not-pull.md` for status/indicator design.
