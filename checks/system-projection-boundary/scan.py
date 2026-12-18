"""Guard Home's Nix sources and lock against OS deployment dependencies."""

import json
import re
import sys
from pathlib import Path


def matches(source, policy):
    address_rule = policy["flowAddresses"]
    address_file = source / address_rule["file"]
    nix_files = sorted(
        file for file in source.rglob("*.nix") if not file.is_symlink() and file.is_file()
    )
    for file in nix_files + [source / "flake.lock"]:
        in_address_list = False
        for number, line in enumerate(file.read_text(encoding="utf-8").splitlines(), 1):
            stripped = line.strip()
            # Only standalone, fully formed string entries in the watcher
            # list are data. Keep checking every other line of this file.
            if file == address_file:
                if stripped == address_rule["openList"]:
                    in_address_list = True
                elif stripped == address_rule["closeList"]:
                    in_address_list = False
                elif in_address_list and re.fullmatch(address_rule["literalPattern"], stripped):
                    continue
            if any(marker in line for marker in policy["deploymentMarkers"]):
                yield file.relative_to(source), number, line


policy = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
source = Path(sys.argv[2])
if not (source / "flake.lock").is_file():
    sys.exit("Cannot check the Home deployment boundary: flake.lock is missing")
violations = list(matches(source, policy))
if violations:
    for file, number, line in violations:
        print(f"{file}:{number}:{line}", file=sys.stderr)
    sys.exit("Home Nix sources and lock must not retain an OS deployment edge")
