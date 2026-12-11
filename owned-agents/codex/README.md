# Managed Codex package

The bare launch package uses the official complete stable release selected
by `hashes.json`, which the package updater refreshes independently.
Existing stable and next servers and their matched clients instead use the
serving manifest selected by `../codex-plain/release.json`. Refreshing the
bare launch package changes no serving manifest or endpoint.

The declared app-server versions (modules/home/profiles/min/codex-<slug>.nix)
are each built from their own release manifest, releases/<version>.json, so
refreshing hashes.json changes none of them. A new version is a new file
here and a new codex-<slug>.nix beside the running ones; codex-current.nix
names the one new sessions start on.

Refresh the manifest with the package updater and run the release, app-server,
and Herdr gates before switching profiles.
