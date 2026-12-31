# Upgrades

## Listener 5.3.5 (matched Home and Listener)

Apply the matched Listener and Home together, with the old writer stopped
and a closed copy of its whole state, the store and the audio. See [his
history, and return](docs/listener-continuity.md). A return to the old
version needs the old store; save the newer history separately.

The words are a new file with the Home, `listener-v5-words.datom`; the old
`listener-words.datom` and `listener.datom` are written no more. A store
of Listener 1.6.0 or 1.9.0 opens directly and keeps its own settings.

What he sees: a long recording is heard in parts, a broken answer goes on to
the next service of his order, and he is told when the disk is slow, when
Listener stopped while he spoke, and when his key began nothing.

## Book tools 0.2.1, and Logos Zero's budget file

The language Ethos is renamed Logos. The `makeshift-tools` input moves to
edb37af (book tools 0.2.1), which reads the fence tag `logos`: a page that
still says `ethos` is changed to `logos` before it is built again.

`logos-zero-budget.nix` takes the place of `ethos-zero-budget.nix`: it writes
`~/.config/nexus/logos-zero.datom` for Logos Zero 55.0.0, with the same three
limits, and its options are `criomosHome.logosZero`.
`~/.config/nexus/ethos-zero.datom` is written no more; the former generators,
which read it, are run by nothing here.

## Listener 1.8.0

The `listener` input moves from 1.6.0 (752e60e8) to 1.8.0 (7f8a5001). The
words of its notices are no longer in its settings: they are one file,
`~/.config/nexus/listener-words.datom`, which its Translator is started with.

Its first start brings the store from format 5 to format 6, which 1.6.0
cannot open: going back takes the store as it was before that start. A store
older than format 5 is opened once by the Home before this one. The running
Listener is kept until the next boot.

## The Flow Nexus through the translator, at next

A new input, `flow-nexus` (`github:LiGoldragon/flow`, its rewrite 1.2.0), and
its module, `flow-nexus.nix`, bring two units: `flow-nexus-next`, the Nexus
with its translator, and `herdr-next-server`, the herdr server its threads run
in. The clients are `flow-next` and `flow-meta-next`, in `~/.local/bin`. It
stands beside the Flow Nexus at main and changes nothing of it: no store, no
socket and no thread is shared, and `flow` stays main's.

After activation it answers `Refused.Unconfigured` to a start until its
settings are set once through `flow-meta-next`; they are kept in
`~/.local/state/nexus/next/flow.memory`. To roll back, drop the import and the
input; what it keeps in the place next may stay.

1.1.3 upgrades the store of 1.0.0 in place at its first start, and 1.0.0 then
refuses it: going back to 1.0.0 takes the store as it was before that start.
1.2.0 does the same to the store of 1.1.3.

## Claude Opus 5.6

Claude Code is 2.1.358. The Claude Agent ACP companion 0.119.2 ships its own
Claude Code, 2.1.355, the version its publisher builds against.
Claude Desktop uses the packaged Claude Code; ChatGPT Desktop is updated
separately and does not get an Anthropic model entry. Pi enables
`anthropic/claude-opus-5-6` from its bundled catalog without changing its
default. The same Anthropic model ID is registered in `llm` and selected by
`llm-opus-medium`, which still accepts a credential only on descriptor 3.
OpenCode retains its existing local default and managed hooks and browser
settings. Hermes carries upstream's Anthropic 5.6 catalog and thinking-mode
support with the Anthropic dependency group declared, without changing user
credentials or model defaults.
Orca Desktop discovers Claude models from the packaged Claude Code. It stays
on 1.4.318 rather than the 1.4.319 release that enables native agent
auto-updates by default.

## Flow outside watcher

The outside watcher remains declared in Home, enabled by Horizon's
per-user AgentStack boolean. It probes the Flow Nexus using AgentStack's configured
client directory. The Home does not package, configure, or run the usage
heartbeat.

## AgentStack gates

The Home reads Horizon's `hasEnabled.agentStack` only through the
read-only `criomosHome.flowAgentStack.enable` option. The Book tools,
Communication and Energy Nexuses, Ethos Zero budget, Flow defaults,
and `codexHarness.enable` default now follow that option, as do the
shared Codex lanes and shared authentication selection. The retired
`capability` field in `flow-agent-stack.json` and
`sharedAuthLink` in `codex-shared-lanes.json` are gone. These Home
gates require the typed boolean. CriomOS's `modules/nixos/userHomes.nix`
still reads the `AgentStack` capability name for embedded Curriculum
until that caller moves with the next CriomOS change.

## Communication Nexus 0.2.1 at main

The `communication-nexus` input moves from 0.1.0 (581bf83) to 0.2.1
(f7a088d). Every target is now the faculty name alone, `{ Role Domain }`
(0.2.0), and `communication-mcp`, its MCP server for threads without a shell,
comes onto PATH beside `communication` and `communication-meta` (0.2.1). 0.1.0
was never activated, so no store of it exists to upgrade. The unit, its
place and its settings are unchanged.

## Communication Nexus 0.1.0 at main

A new unit, `communication-nexus`, runs the Communication Nexus pair
(`github:LiGoldragon/communication-nexus` 581bf83) at main, and the clients
`communication` and `communication-meta` come onto PATH, with
`~/.config/nexus/communication.datom` holding `{ main }`. It replaces nothing.
After activation it answers `CommunicateRefused.Unconfigured` until its
settings are set once through `communication-meta` (the list is in the
communication-nexus README: the credential's GoPass path
`matrix.org/machine`, the reader, the living's Matrix id, the device, the
Flow program, the timings, the choosing); they are kept in
`~/.local/state/nexus/main/communication.matrix` across restarts. To roll
back, drop the import and the input; the memory file may stay.

The Flow clients are `flow` and `flow-meta` (branch w0f8-90d453; needs a Flow whose binaries carry these names, so `flow-0550` is repinned in the same change). `~/.local/bin/flow-nexus` and `~/.local/bin/flow-nexus-meta` are removed and `~/.local/bin/flow` and `~/.local/bin/flow-meta` take their place; the versioned clients are `flow-<version>` and `flow-meta-<version>`; the configure unit runs `flow-meta`. The hook is `~/.local/bin/flow-hook` (was `flow-nexus-hook`; no alias). The daemon, the units, the sockets and `~/.config/nexus/flow-nexus.datom` are unchanged. Whatever names the old clients by path moves with it: CriomOS's `harness-update` notify command, the Energy Nexus's configured Flow program (`Configure.Program.{ Flow /home/li/.local/bin/flow }`), and the generated skills and agent definitions (Curriculum regeneration).

Flow 0.54.7: matched Flow 5d70c7b8 and Energy 0.3.2 cd4c85c0; ordinary/meta clients and hooks come from the same Flow package. The 0540 unit/place and 3G memory/zero-swap limit remain. Before activation, preserve a verified stopped-store backup: the upgraded Flow store is incompatible with 0.54.6.

## Next Flow 0.17.0 and next Message 0.17.0 (next slot moves together)

The next slot moves from Flow 0.16.0 / Message 0.16.0 to Flow 0.17.0
(`90813568`) / Message 0.17.0 (`481b579f`), together: both repin
meta-signal-flow 11.0.0, and a 0.16 Message cannot decode 0.17 Flow's new
`FlowExited`/`FlowRetired` refusals. Units, anchors, sockets and clients are
unchanged; stable is untouched. The 0.16 next stores open under 0.17
unchanged (witnessed on ouranos: `flow-next 'List.{}'` kept its bindings and
`message-next` kept its receipts), so no store is moved.

Activating: restart `flow-nexus-next`, then `flow-configuration-next` (its
`MessageNexusPath` names the 0.17 message-nexus; Flow reads it at start, so
restart `flow-nexus-next` once more after it), then `message-nexus-next`.
Rollback: the previous generation; the stores are shared with 0.16.

## Next Flow 0.16.0 and next Message 0.16.0 beside the stable pair

Additive: stable Flow 0.14.0 (`flow-nexus.service`) and stable Message
0.14.0 (`message-daemon.service`) keep their units, sockets and stores.
Three units are added — `flow-nexus-next`, `flow-configuration-next`,
`message-nexus-next` — on anchors of their own (`lib/stable-next-service.nix`):

- sockets `%t/flow-next/flow/{flow,flow-meta}.sock` and
  `%t/message-next/message/{message,message-owner}.sock`;
  `%t/message-next/flow` links to next Flow's socket directory;
- fresh stores `~/.local/state/flow-next/.local/state/flow/flow.sema` and
  `~/.local/state/message-next/.local/state/message/message.sema`;
- clients `flow-next`, `flow-next-meta`, `message-next`, `message-next-meta`.

Both Flows observe the same Herdr and launch through the same Codex servers.
`flow-configuration-next` prints `Configured.{ … NexusRestartRequired }`: the
Message admission (`MessageNexusPath`, `MetaAspects`) is read live, and the
Codex fields it repeats are the ones the unit's environment already sets, so
no restart is owed.

### Activating

`systemctl --user daemon-reload`, then `systemctl --user status
flow-nexus-next flow-configuration-next message-nexus-next`; the
configuration unit must be `active (exited)`. Witness with `flow-next
'List.{}'` and one `message-next-meta 'Send.{ … }'` to a known flow.

### Rollback

Nothing stable is touched, so rollback is disabling the three next units (or
activating the previous generation). The next stores may be deleted; no
other state refers to them. No countdown is armed: no unit here can take
network or remote access away.

### Promotion (the rolling step)

When next is trusted: point the stable modules at the next revisions (the
0.16 unit bodies in `profiles/min/flow-message-next.nix` are functions of an
instance and apply to the stable instance unchanged), retire the 0.14
messenger store as the stable upgrade requires, move callers to the stable
names, and the next slot is free for the following version.

## Claude Remote Control removal

The `claude-remote-control` user service, its `criomos.claudeRemoteControl`
options, and its contract check are removed. Every minimum Home profile
previously started a persistent Claude session owner with `Restart=always`
and `RestartSec=2s`; nothing declares one now, and there is no disabled
option or compatibility stub to migrate. Any per-user projection that set
`criomos.claudeRemoteControl.workingDirectory` or `.spawn` must drop that
setting — the option no longer exists and evaluation fails on it.

Activating this generation removes the unit from the Home-managed set. A unit
already running from the previous generation survives activation, so stop and
disable it once on each account that had it:
`systemctl --user disable --now claude-remote-control.service`. Claude Code
remains installed and unchanged as a terminal harness. The independent
`codex-remote-control` owner is untouched.

## Flow identity helper

After activating a generation pinned to `harness`'s `flow-id`, a parent flow claims its lane with `flow-id codex --flows-root /absolute/flows-root` or `flow-id claude --flows-root /absolute/flows-root --parent-session UUID` before writing its first artifact.

Codex starts from normalized UUID characters `[23:29]`; Claude accepts a canonical lowercase RFC 4122 UUIDv4 or UUIDv5 parent session with variant nibble `8`, `9`, `a`, or `b` and starts from its first six literal hexadecimal characters. New private Claude markers retain the UUID version. The alias is `FLOW_ID`; its lane is `FLOW_DIRECTORY`. Existing unmarked lanes remain collisions and are never overwritten. Child threads receive those parent values and do not claim lanes.

Claude callers with malformed, unsupported-version, noncanonical, or invalid-variant parent IDs must provide the authoritative canonical UUIDv4 or UUIDv5 parent session. The Home wrapper does not infer or fall back to a Claude environment variable.

The current `harness` pin publishes each versioned marker only after complete
private metadata is ready under a stable private claim lock. A concurrent
parent claim therefore cannot read a partial marker; malformed markers still
fail closed. New Claude markers encode `uuid-version=uuid-v4` or
`uuid-version=uuid-v5`; deployed untyped v4 markers stay compatible.

## Terminal scopes survive a kernel OOM kill

This generation installs `~/.config/systemd/user/app-ghostty-.scope.d/oom-policy.conf`
(`OOMPolicy=continue`) and starts the rescue terminal scope with the same
property. Ghostty's per-surface `app-ghostty-surface-transient-<pid>.scope`
units no longer stop, together with every process in them, when the kernel
OOM killer takes one of their processes; the user manager's
`DefaultOOMPolicy=stop` stays in force for everything else.

Activation only links the drop-in and reloads the user manager; no service
restarts. Surfaces opened after that reload carry `OOMPolicy=continue`
(`systemctl --user show app-ghostty-surface-transient-<pid>.scope -p OOMPolicy`);
a surface that was already running keeps the `stop` it was started with until
it is closed and reopened. Live sessions are not interrupted.

## Chroma 0.3.1 Datomic configuration cutover

This generation pins Chroma `0.3.1` at
`1b626d9dc325459be6c825d0c5a59a7d245d1edd`. Chroma now reads only the
schema-authored, positional `$XDG_CONFIG_HOME/chroma/config.datom`; the
legacy `config.dotos` is removed during Home activation. The Home module
projects the same concerns, palettes, adapters, template paths, Pi control,
font size, schedules, and defaults into the current Datomic `Config` anatomy.
The legacy solar labels are projected to their typed minute values: extremely
early/very early/early/on time/late/very late/extremely late become
`-120/-60/-30/0/30/60/120`.

Activate the complete Home generation. Do not run a pre-0.3 Chroma daemon
against `config.datom`, and do not retain or manually convert a Dotos config:
the declarative Home source owns the canonical file and removes the obsolete
one. A rollback is likewise a complete previous Home generation, which
recreates its matching configuration before starting its matching Chroma.

## Orchestrate 0.26.0 WireContract cutover

This Home generation pins Orchestrate commit
`dadd537bbd2ed2ffc5260fffc5735f9f020cc774` (0.26.0). It is a coordinated
breaking ordinary and meta socket replacement: ordinary frames are generated
WireContract `1/6` frames and privileged frames are `2/5` frames. Install the
Nexus and both client wrappers as one Home generation; no legacy envelope,
parser, or text compatibility path remains.

Before activation, verify the target user, source revision, and Lojix
transport identify the same deployment target. The 0.25 Nexus must be stopped
before the read-only candidate can open its existing Sema store. Run
`orchestrate-upgrade-preflight` with the same XDG state and runtime roots as
the service, and proceed only on `active legacy PathLock rows: 0`. A running
0.25 process correctly makes this preflight fail with its database lock held;
that is not permission to bypass the preflight.

The schema version, Sema families, hashes, configuration, complete Lock facts,
and ID allocator are unchanged. Keep
`$XDG_STATE_HOME/orchestrate-nexus/orchestrate-nexus.sema` in place. Do not
move or import the retired `$XDG_STATE_HOME/orchestrate/` store. After the
declarative Home activation, verify both sockets, `Observe.Locks`, a complete
Lock, the typed duplicate-name refusal, and Release by returned ID. Verify the
meta Configure reply separately; a configuration change still binds only on a
later restart.

For rollback, activate the previously pinned 0.25 Home generation as one
generation, including its matching ordinary and meta wrappers. The durable
schema is shared, so no data conversion or store restore is needed. Do not
mix a 0.25 client with a 0.26 Nexus (or conversely), and do not roll back if a
subsequent release has changed the declared Sema schema without a separately
approved migration review.

## Agent messaging consolidation

This generation removes Agent Intercom packages, Pi adapters, and Claude and
Codex MCP registration from Home. Messenger is the sole supported agent
message route. Ordinary `codex`, `claude`, and Codex Remote Control remain
separately owned by their canonical pinned packages.

Desktop-app support is independently selected only when the projected node
behaves as Edge, the user has cumulative medium capability, and the package
is actually available for the target platform. There is no shared
architecture gate. Keep the Horizon producer and the CriomOS consumer on
their matching removal revisions before activating this Home generation. A
non-Edge or minimum-only profile deliberately receives no Claude/ChatGPT
Desktop handlers; `codex-remote-control` remains a minimum profile service.

## ChatGPT Desktop stock boundary with Node-report workaround

This generation retains the stock ChatGPT Desktop boundary: its bundled
`resources/codex` Desktop Core remains vendor byte-for-byte, and the wrapper
neither forces the local-daemon route nor clears vendor CLI/App Tools selection
variables. The Wayland launch argument remains unchanged.

The vendor `app.asar` has one narrowly scoped, byte-length-preserving change:
the single Linux `isLinux() && process.report` guard in `@parcel/watcher`'s
vendored `detect-libc` helper becomes `false /* nix:skip report */`. Deployed
stock 26.901.20858 repeatedly crashed with `SIGILL` in its Git worker at
Node's diagnostic-report CFI trap. The guard is the sole ASAR process-report
call and matches that native stack, so its exact JavaScript invocation is an
inference rather than a dynamic trace. The package contract derives its
expected ASAR independently from the signed vendor archive and rejects every
difference except this one guard.

Deploy the complete Home generation through the normal declarative path. Do
not patch the installed application, replace `resources/codex`, or add any
Desktop-to-persistent-Codex bridge. A new Desktop window uses the vendor
private Core; it is not a client of `codex-remote-control` and does not share
that owner's process-local state.

The independent persistent owner remains for terminal Codex routing and phone
Remote Control. The VSCodium sidebar and full-access defaults are unchanged.
Do not restart `codex-remote-control` merely for this Desktop rollback. The
package check compares the delivered ASAR and bundled Core with
an independently extracted fixed-output OpenAI archive and exercises the
generated wrapper with inherited vendor variables plus Wayland selection.

## Claude Fable 5.1

This generation moves the declared Claude Code CLI, Claude Code VSIX, and
Claude Desktop together. Claude Code 2.1.257 introduced
`claude-fable-5-1` and made it the current Fable picker entry, while the
package is pinned at 2.1.258.

Deploy the resulting Home revision, then verify the installed CLI with
`claude --version`. To start a new terminal session with Fable, use
`claude --model claude-fable-5-1`; in Claude Desktop, browser, and mobile,
choose **Fable 5.1** from the upstream model picker. Fable 5.1 uses 30-day
safety-monitoring retention by default; do not select it where that retention
is unacceptable.

Do not use a stateful Claude Code update or allow Desktop to download its own
CLI. If the post-activation CLI is not the pinned version, repair the
declarative generation before creating further sessions.

## Orchestrate 0.25.0 Lock contract

This is a breaking ordinary-socket cutover from `PathLock` registration to
`Lock`, `Release.{id}`, and `Observe.Locks`. Before activating the Home
generation, stop the 0.24 Nexus and release every active legacy PathLock with
the 0.24 client.

Run the zero-argument, read-only candidate against the same XDG roots used by
the per-user Nexus:

```text
orchestrate-upgrade-preflight
```

Proceed only when it prints `active legacy PathLock rows: 0`. A nonzero result
means start the 0.24 Nexus, release its active legacy PathLocks, stop it, and
run the candidate again. The 0.25 Nexus checks the same condition at startup;
it does not migrate old rows or infer their Flow attribution.

After the new Nexus starts, use the wrapper with `Lock.{name flow
[/absolute/path] reason}`, confirm the complete `Locked` reply, observe it with
`Observe.Locks`, and release it by the returned integer ID. The wrapper fallback
and unconditional zero-argument service shape remain unchanged.

## Orchestrate Nexus

Home starts `orchestrate-nexus` for every user. The retired
`orchestrate-daemon` service, its PersonaDevelopment gate, its seven-argument
startup contract, and the `PERSONA_ORCHESTRATE_*` client variables are removed.

The Nexus starts with its built-in default configuration. Home provides no
bootstrap writer, frame, or configuration file. Its client wrappers set
`ORCHESTRATE_SOCKET` and `ORCHESTRATE_META_SOCKET` to the standard user runtime
paths.

The Nexus uses `$XDG_STATE_HOME/orchestrate-nexus/orchestrate-nexus.sema`. The
legacy `$XDG_STATE_HOME/orchestrate/orchestrate.sema` store is deliberately
left in place and is neither opened nor migrated.
