# Managed Codex package

The canonical package uses the exact official complete stable package
from the checked release manifest, hashes.json, which the package updater
keeps at the latest release. The plain, stable and next profiles share that
package. Each remains a distinct runtime with its own configuration, session
home and, where configured, app-server endpoint.

The declared app-server versions (modules/home/profiles/min/codex-<slug>.nix)
are each built from their own release manifest, releases/<version>.json, so
refreshing hashes.json changes none of them. A new version is a new file
here and a new codex-<slug>.nix beside the running ones; codex-current.nix
names the one new sessions start on.

Refresh the manifest with the package updater and run the release, app-server,
and Herdr gates before switching profiles.
