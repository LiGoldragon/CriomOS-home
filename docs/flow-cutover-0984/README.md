# Flow 0.98.4 — heartbeat reader input for the deployment owner

This is a patch for the operational Primary reader, not an activation script. It changes no live file. On Flow 0.98.4 that reader must query pages, standing faculties and Inspect by faculty, parse the new Configuration shape, and read the post-sitting default Herdr session. The patch also uses Orchestrate's current Observe: Observe.Locks returns a retired-request reply, not an empty lock set.

| Input | SHA-256 |
|---|---|
| Required existing flows/heartbeat/read.sh (git blob 1311455f04153ea1aa9823f00355f41f18f42a9b) | 360dda9adc39019533a072837a33c8588300a8da57b7a8f628324512537020cb |
| heartbeat-reader-0984.patch | aa5152fc687ffa743f904fcd045710ebaf1d8a46d4835d8ff5dbbd25a62b5c0f |
| Expected resulting flows/heartbeat/read.sh | aff836976b49ee3e22687fcc6b2ea00131103d063fee1b0c37d9623fe6e11d74 |

**P3:** Obtain that exact preimage from the reader's owner. It was observed in an independently dirty workspace; do not stage or publish those underlying edits on the owner's behalf. In a disposable source tree containing the verified preimage, verify the patch hash and run `git apply --check`, then `git apply`, check the resulting hash and `bash -n`. No fuzzy patching or rebasing across drift. The patch does not change settings.datom. Have the owner publish the derived reader on a ledger branch, or package it in R from an authorized immutable preimage. Identify the exact path and hash that role:heartbeat:0 invokes. A Home pin alone does not install a file in Primary. **If the owner, preimage, or wiring cannot be proved, keep the heartbeat held; do not patch /home/li/primary in place.**

On the candidate, check the exact returned faculty, flow and native session, the model/effort, page and standing seats, working/locked exclusions, and the selection of the default Herdr session. A recorded Notice delivery and independent observation of the matching Heartbeat turn are required by the runbook. Do not enable the outside watcher: 0.98.4 has no Answer query. Preserve the 0.97 reader, pins and configuration for rollback.
