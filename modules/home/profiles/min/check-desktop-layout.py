"""Publish a standalone niri layout only after checking the whole configuration."""
import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

import kdl


def check(niri, base, source, checked, systemctl, notifier):
    checked.parent.mkdir(parents=True, exist_ok=True)
    error = checked.with_suffix(checked.suffix + ".error")
    try:
        document = source.read_bytes()
    except FileNotFoundError:
        document = b""

    with TemporaryDirectory(prefix=".desktop-layout-", dir=checked.parent) as directory:
        stage = Path(directory)
        layout = stage / source.name
        combined = stage / "config.kdl"

        def reject(detail):
            message = f"{source}: {detail}"
            print(message, file=sys.stderr)
            if error.is_file() and error.read_text() == message:
                return
            (stage / "error").write_text(message)
            os.replace(stage / "error", error)
            subprocess.run([systemctl, "--user", "--no-block", "start", notifier], check=True)

        try:
            nodes = kdl.parse(document.decode()).nodes
        except (ValueError, kdl.ParseError) as exc:
            reject(str(exc))
            return
        if any(node.name == "include" for node in nodes):
            reject("An include is not allowed. The desktop layout is one standalone KDL file.")
            return

        layout.write_bytes(document)
        combined.write_bytes(f'include "{layout.name}"\n'.encode() + base.read_bytes())
        result = subprocess.run(
            [niri, "validate", "--config", combined], capture_output=True, text=True
        )
        if result.returncode:
            reject(result.stderr.strip())
            return

        error.unlink(missing_ok=True)
        if not checked.is_file() or checked.read_bytes() != document:
            os.replace(layout, checked)


if __name__ == "__main__":
    niri, base, source, checked, systemctl, notifier = sys.argv[1:]
    check(niri, Path(base), Path(source), Path(checked), systemctl, notifier)
