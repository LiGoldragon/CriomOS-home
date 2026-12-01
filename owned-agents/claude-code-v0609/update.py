#!/usr/bin/env python3
"""Update only the dedicated Linux x86-64 Claude Code v0609 pin."""

import argparse
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parents[2] / "scripts"))

from owned_ai_updater import (  # noqa: E402
    fetch_json,
    fetch_text,
    hex_to_sri,
    load_json,
    resolve_checkout_root,
    save_json,
    should_update,
)

RELEASE_BASE = (
    "https://storage.googleapis.com/"
    "claude-code-dist-86c565f3-f756-42ad-8dfa-d59b1c096819/claude-code-releases"
)
PACKAGE = "claude-code-v0609"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, help="CriomOS-home checkout to update")
    parser.add_argument("--show-current", action="store_true")
    args = parser.parse_args()
    root = resolve_checkout_root(args.root, PACKAGE)
    pins_file = root / "owned-agents" / PACKAGE / "hashes.json"
    current = load_json(pins_file)
    if args.show_current:
        print(current["version"])
        return

    version = fetch_text(f"{RELEASE_BASE}/latest").strip()
    if not should_update(current["version"], version):
        print(f"{PACKAGE}: already up to date")
        return
    manifest = fetch_json(f"{RELEASE_BASE}/{version}/manifest.json")
    if manifest["version"] != version:
        raise SystemExit(f"{PACKAGE}: version pointer and manifest disagree")
    checksum = manifest["platforms"]["linux-x64"]["checksum"]
    save_json(pins_file, {"version": version, "hashes": {"x86_64-linux": hex_to_sri(checksum)}})
    print(f"{PACKAGE}: pinned {version}; rebuild and run the paste gate before selection")


if __name__ == "__main__":
    main()
