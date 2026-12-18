"""Probe the same scanner used for the repository, against disposable trees."""

import subprocess
import sys
import tempfile
from pathlib import Path


scanner, policy = sys.argv[1:]
watcher = "modules/home/profiles/min/default.nix"
address = '"{ Mind lojix Sol }"'
watcher_text = "{\n  addresses = [\n    " + address + "\n  ];\n}\n"


def check(files, expected=None):
    with tempfile.TemporaryDirectory() as scratch:
        root = Path(scratch)
        for name, contents in ({"flake.lock": "{}\n", watcher: watcher_text} | files).items():
            file = root / name
            file.parent.mkdir(parents=True, exist_ok=True)
            file.write_text(contents, encoding="utf-8")
        result = subprocess.run(
            [sys.executable, scanner, policy, str(root)],
            capture_output=True, text=True, check=False,
        )
        if expected is None:
            assert result.returncode == 0, result.stderr
        else:
            assert result.returncode == 1 and expected in result.stderr, result.stderr


check({})
check(
    {watcher: watcher_text.replace("\n}\n", "\n  home.packages = [ pkgs.lojix ];\n}\n")},
    f"{watcher}:5:",
)
check({watcher: watcher_text.replace(address, address + " pkgs.lojix")}, f"{watcher}:3:")
check({watcher: watcher_text.replace(address, '"/run/lojix/ordinary.sock"')}, f"{watcher}:3:")
check({watcher: f"{{ reference = {address}; }}\n"}, f"{watcher}:1:")
check({"elsewhere.nix": watcher_text}, "elsewhere.nix:3:")
check(
    {"modules/home/profiles/min/dictation.nix":
        '{ home.sessionVariables.LOJIX_OWNER_SOCKET = "/run/lojix/meta.sock"; }\n'},
    "modules/home/profiles/min/dictation.nix:1:",
)
check({"deploy.nix": '{ script = "lojix-meta Deploy.Host"; }\n'}, "deploy.nix:1:")
check({"flake.lock": '{"nodes":{"lojix":{"locked":{"repo":"lojix"}}}}\n'}, "flake.lock:1:")
print("projection boundary: Flow address accepted; package, socket, deploy, and lock edges rejected")
