# Flow 0.43 configured candidate

This is a separately authored package. No service selects it, and this change
does not activate it or alter the declared Flow 0.40.12 and 0.42 slots.

## Immutable source contract

- Flow: `95fba267386b93174bbb10844343fc5ac5282f48`
- Flow source NAR: `sha256-U0PUvaWPFVFJ5IuXmmlSrQHePrINflUpSoBo6rDZ1rk=`
- meta-signal-flow, through Flow's Cargo contract:
  `3e3696ad9d0fe6a2d7ac1dd120a9618f950e3ef4`
- Constructor: `lib.<system>.mkFlowPackage { defaultConfiguration; }`

The constructor rejects missing and extra fields. The caller supplies the six
top-level fields `sourceRoot`, `runtimeDirectory`, `stableCodex`, `nextCodex`,
`harnessProfiles`, and `metaAspects`. Each Codex endpoint supplies exactly
`clientPath`, `home`, `controlSocketPath`, and `roster`. Each harness profile
supplies exactly `harnessKind`, `commandSigils`, `interruptKeys`, and
`submitKeys`.

## Declared caller data

The values are projected from the same Home declarations that authored the
existing `Configure.Nexus` request in `packages/flow-deployment/default.nix`:

- source root: `/home/li/primary`
- runtime directory: `/run/user/1001/flow40-rt`
- stable Codex home and control socket:
  `/home/li/.codex-next` and
  `/home/li/.codex-next/app-server-control/app-server-control.sock`
- stable roster: `gpt-5.6-sol`, `gpt-5.6-luna`
- next Codex home and control socket, evaluated from the declared candidate:
  `/home/li/.codex-next-8mkkxq293hk2` and
  `/home/li/.codex-next-8mkkxq293hk2/app-server-control/app-server-control.sock`
- next roster: `gpt-6.1-sol`, `gpt-6-sol`, `gpt-6-luna`, `gpt-6-astra`
- Claude profile: command sigils `/`, `!`, `#`; interrupt keys `esc`, `esc`;
  submit key `enter`
- Codex profile: command sigils `/`, `!`; interrupt key `esc`; no submit key
- meta aspects: `Psyche`

The constructor derives the Curriculum socket as
`/run/user/1001/flow40-rt/curriculum/curriculum.sock` and fixes the message
Nexus path and binary to `None` and the lease to 60. The generated Rust
derivation records the stable client as
`/nix/store/ma56d8vafpn53kzjmcjay0b1sd7zphkw-codex-stable-flow-client/bin/codex-stable-flow-client`
and the next client as
`/nix/store/nmr4py6p0kwwza41l0gkhsa13k9971jb-codex-next-flow-client/bin/codex-next-flow-client`.

## Evaluation and build boundary

Strict evaluation succeeded:

- package derivation:
  `/nix/store/ynpbd69yg1zkq2y68yjyf5vnd7ap9i0p-flow-configured-0.43.0.drv`
- package output:
  `/nix/store/vgkld9ig0xs2mxv6qxslga7nf21v4acr-flow-configured-0.43.0`
- generated configuration derivation:
  `/nix/store/n69jxxrlwa7pk018z9b5fwzhwfx47skd-flow-default-configuration.rs.drv`
- generated configuration output:
  `/nix/store/w3nsvhqdapqf885jwks0gdah04344nhv-flow-default-configuration.rs`

Two authorized remote-only build attempts used
`ssh-ng://nix-ssh@prometheus.goldragon.criome`, `--max-jobs 0`, and
`--option fallback false`. It did not build: the daemon reported
`failed to start SSH connection` and then `Failed to find a machine for remote build!`.
Both stopped at that same connection boundary. Local execution remained disabled. Thus the caller is evaluated and
configuration-validated, but it has no successful package-build receipt yet.

The standalone system selector used only to evaluate this Home flake is
`{ outputs = _: { system = "x86_64-linux"; }; }`, with NAR
`sha256-KW3DUTifDJ6m2JuYiTVtJz+9ieAgqjCb46wgrMqxJJU=`. It is not a full
Lojix Home materialization. The active Lojix-projected Horizon, system, and
deployment inputs remain unavailable here, so this work carries no whole-Home
generation or activation-script receipt.

## Gate

The package remains non-activated. Activation, slot selection, seat movement,
and retirement of either existing slot require their separate runtime and Home
handoffs.
