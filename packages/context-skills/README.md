# Context skill reconciliation

The source writer projects explicit `visibility: skill` on knowledge, vision,
role and state modules. The four targets are `.agents/skills` (Codex),
`.claude/skills`, `.opencode/skills` and `.pi/skills`. The retired
`.codex/skills` root may be read for cleanup; it is never written.
`.codex/agents` is out of scope.

The source adapter reads legacy `kind/topic/N.md` (including spans and
`all`), legacy `role/topic.md`, nested `kind/topic/N.M.R.md`, and root
`kind:topic:N.M.R.md`. It preserves the published skill spelling and actual
source path. For duplicate detection, `N` and `N.0.0` are one identity,
as are nested and root files for the same full version.

A new workspace can use the package defaults. An existing override must keep
its source routes, custody checks, lock, and ownership record. Deploying only
the base package does not replace an effective ExecStart override. The
operator must pin the package's generator and reconciler together and set
the four-surface configuration explicitly. Use the approved source cohort
and do not start a watcher or invoke the writer until release approval.

If there is owned preimage drift, the writer fails closed. For a deliberate
hand-cut migration, an operator can approve an exact JSON receipt:
`ownershipSHA` is the current ownership file's SHA-256, `inputs` maps
configured source names to candidate commits, and `drift` maps each
differing owned path to its observed mode and SHA-256 pair, or null if
absent. Bind this by setting `preimageMigration.receipt` and
`preimageMigration.sha256` in the operator-controlled configuration. A
different preimage, receipt, ownership epoch, ref target, or foreign
destination collision still refuses. A prior initial-transfer check, if
configured, is also retained.

Before cutover capture the effective unit/configuration, the prior ownership
file, and a byte/mode snapshot of the four managed trees and retired tree
(absence included). Verify the preimage with `--preflight` on an isolated copy
using the actual entry point, then verify no-stop deployment and witness
authority. A live rollback must compare the observed postimage before
restoring only changed owned files and the prior ownership and configuration;
it must not blindly replace whole directories or overwrite unrelated work.
Keep `.codex/agents` untouched on both paths.
