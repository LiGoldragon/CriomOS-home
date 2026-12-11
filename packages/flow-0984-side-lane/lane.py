"""Explicit lifecycle of the side lane; realization does not run this program."""

import argparse
import json
import os
from pathlib import Path
import stat
import subprocess
import sys
import tempfile
import time


def directory(path):
    """Create an owned private directory, never follow a link into another lane."""
    if path.absolute() != path.resolve():
        raise ValueError(f"symbolic link in lane path: {path}")
    path.mkdir(parents=True, exist_ok=True, mode=0o700)
    if path.stat().st_uid != os.getuid():
        raise ValueError(f"not owned by this user: {path}")


def declare_file(path, text):
    if path.is_symlink():
        raise ValueError(f"refusing a linked configuration file: {path}")
    with tempfile.NamedTemporaryFile(
        mode="w", encoding="utf-8", dir=path.parent, delete=False
    ) as temp:
        temp.write(text)
    Path(temp.name).replace(path)


class Lane:
    def __init__(self, config):
        self.config = config
        self.name = config["place"]
        self.home = Path.home()
        self.user_runtime = Path(os.environ["XDG_RUNTIME_DIR"])
        if not self.user_runtime.is_absolute() or self.user_runtime.resolve() != self.user_runtime:
            raise ValueError("the user manager runtime directory must be absolute and not a link")
        self.runtime_name = f"nexus/{self.name}"
        self.curriculum_runtime_name = f"{self.runtime_name}-curriculum"
        self.runtime = self.user_runtime / self.runtime_name
        self.curriculum_runtime = self.user_runtime / self.curriculum_runtime_name
        self.curriculum_socket = self.curriculum_runtime / "curriculum/curriculum.sock"
        self.state = self.home / ".local/state/nexus" / self.name
        self.configuration = self.home / ".config" / f"nexus-{self.name}"
        self.flow_unit = f"flow-nexus-{self.name}.service"
        self.curriculum_unit = f"curriculum-{self.name}.service"

    def run_unit(self, unit, runtime_directories, properties, environment, executable, *args):
        command = [
            self.config["systemdRun"], "--user", "--collect", f"--unit={unit}",
            f"--property=RuntimeDirectory={' '.join(runtime_directories)}",
            "--property=RuntimeDirectoryMode=0700",
            "--property=UMask=0077",
            *(f"--property={value}" for value in properties),
            self.config["env"], "-i",
            *(['NOTIFY_SOCKET=${NOTIFY_SOCKET}'] if "Type=notify" in properties else []),
            *(f"{key}={value}" for key, value in environment.items()),
            executable, *args,
        ]
        subprocess.run(command, check=True)

    def environment(self):
        return {
            "HOME": str(self.state / "execution-home"),
            "XDG_CONFIG_HOME": str(self.configuration),
            "XDG_STATE_HOME": str(self.state),
            "PATH": self.config["path"],
        }

    @property
    def place_file(self):
        return self.configuration / "nexus" / self.name / "flow-nexus.signal"

    @property
    def selector(self):
        return self.configuration / "nexus/flow-nexus.datom"

    @property
    def selection(self):
        return f"{{ {self.name} }}\n"

    def compile_place(self, scratch):
        source = scratch / "place"
        compiled = scratch / "compiled"
        source.write_text(
            f"{{ «{self.name}» «{self.runtime}» «{self.state}» }}\n", encoding="utf-8"
        )
        subprocess.run(
            [self.config["configure"], f"Compile.{{ «{source}» «{compiled}» }}"], check=True
        )
        return compiled

    def verify_place(self):
        for file in (self.selector, self.place_file):
            if file.resolve() != file or not file.is_file():
                raise ValueError(f"expected a regular private Place file: {file}")
        if self.selector.read_text(encoding="utf-8") != self.selection:
            raise ValueError("private selector no longer names the side lane")
        with tempfile.TemporaryDirectory() as scratch:
            expected = self.compile_place(Path(scratch)).read_bytes()
        if self.place_file.read_bytes() != expected:
            raise ValueError("compiled private Place differs from the side-lane plan")

    def start(self, contexts, records):
        if not os.access(self.config["herdr"]["executable"], os.X_OK):
            raise ValueError("the authorized incumbent Herdr executable is not present")
        for root in (*contexts, records):
            if not root.is_absolute() or not root.is_dir():
                raise ValueError(f"expected an existing absolute directory: {root}")
        for path in (self.runtime, self.curriculum_runtime):
            if path.exists() or path.is_symlink() or path.resolve() != path:
                raise ValueError(f"start requires an unused lane runtime: {path}")
        for path in (self.state, self.state / "execution-home", self.configuration / "nexus" / self.name):
            directory(path)
        matrix = self.state / "flow.sema"
        if matrix.is_symlink() or (
            matrix.exists() and not (stat.S_ISREG(matrix.stat().st_mode) and matrix.stat().st_nlink == 1)
        ):
            raise ValueError("lane Matrix is not a regular unlinked file")
        target = self.place_file.parent
        with tempfile.TemporaryDirectory(dir=target) as scratch:
            compiled = self.compile_place(Path(scratch))
            if self.place_file.is_symlink():
                raise ValueError("lane Place file is a symbolic link")
            compiled.chmod(0o600)
            compiled.replace(self.place_file)
        declare_file(self.selector, self.selection)
        receipt = self.config["promptReceiptMilliseconds"]
        declare_file(target / "flow-nexus-native-prompt-receipt-wait-ms.datom", f"{receipt}\n")

        psyche, mind, field = contexts
        self.run_unit(
            self.curriculum_unit,
            (self.curriculum_runtime_name, str(self.curriculum_socket.parent.relative_to(self.user_runtime))),
            ["Type=exec"],
            self.environment() | {
                "XDG_RUNTIME_DIR": str(self.curriculum_runtime),
                "CURRICULUM_CONTEXT_LAYOUT": "2",
                "CURRICULUM_CONTEXT_REFRESH_PROGRAM": self.config["refresh"],
                "CURRICULUM_PSYCHES_REPOSITORY_DIR": str(psyche),
                "CURRICULUM_MIND_CONTEXT_DIR": str(mind),
                "CURRICULUM_FIELD_CONTEXT_DIR": str(field),
                "CURRICULUM_ROLES_FILE": self.config["roles"],
                "CURRICULUM_RECORDS_DIR": str(records),
            },
            self.config["curriculum"],
        )
        deadline = time.monotonic() + self.config["readinessSeconds"]
        while not self.curriculum_socket.is_socket():
            if time.monotonic() >= deadline:
                raise ValueError(f"Curriculum did not bind {self.curriculum_socket}; inspect before retrying")
            time.sleep(0.1)
        self.run_unit(
            self.flow_unit, (self.runtime_name,),
            ["Type=notify", "NotifyAccess=main", f"Requires={self.curriculum_unit}", f"After={self.curriculum_unit}"],
            self.environment() | {
                "XDG_RUNTIME_DIR": str(self.runtime),
                "FLOW_SIDE_HERDR_ROOT": str(self.home / self.config["herdr"]["configuration"]),
                "FLOW_SIDE_USER_RUNTIME": str(self.user_runtime),
            },
            self.config["flow"] + "/flow-nexus-daemon", self.name,
        )

    def plan(self):
        print(json.dumps({
            "place": self.name, "state": str(self.state), "configuration": str(self.configuration),
            "flowUnit": self.flow_unit, "curriculumUnit": self.curriculum_unit,
            "ordinarySocket": str(self.runtime / "flow.sock"), "metaSocket": str(self.runtime / "flow-meta.sock"),
            "curriculumSocket": str(self.curriculum_socket), "flowBin": self.config["flow"],
            "curriculum": self.config["curriculum"], "herdr": self.config["herdr"],
        }, indent=2))

    def stop(self):
        subprocess.run([self.config["systemctl"], "--user", "stop", self.flow_unit, self.curriculum_unit], check=True)

    def client(self, name, arguments):
        executable = self.config["flow"] + "/" + name
        environment = self.environment() | {"XDG_RUNTIME_DIR": str(self.runtime)}
        if name == "flow":
            environment["FLOW_SOCKET"] = str(self.runtime / "flow.sock")
        elif name == "flow-meta":
            self.verify_place()
        else:
            # The restricted Codex binding view is identity, not routing.
            binding = os.environ.get("FLOW_MCP_CODEX_BINDINGS")
            if binding is not None:
                environment["FLOW_MCP_CODEX_BINDINGS"] = binding
            arguments = [str(self.runtime / "flow.sock"), *arguments]
        os.execve(executable, [executable, *arguments], environment)


def main():
    os.umask(0o077)
    settings = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
    parser = argparse.ArgumentParser()
    actions = parser.add_subparsers(required=True, dest="action")
    start = actions.add_parser("start")
    for key in ("psyche", "mind", "field", "records"):
        start.add_argument(key, type=Path)
    actions.add_parser("plan")
    actions.add_parser("stop")
    for client in ("flow", "flow-meta", "flow-mcp"):
        actions.add_parser(client).add_argument("arguments", nargs=argparse.REMAINDER)
    args = parser.parse_args(sys.argv[2:])
    lane = Lane(settings)
    if args.action == "start":
        lane.start((args.psyche, args.mind, args.field), args.records)
    elif args.action == "plan":
        lane.plan()
    elif args.action == "stop":
        lane.stop()
    else:
        lane.client(args.action, args.arguments)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError) as error:
        sys.exit(f"Side lane: {error}")
