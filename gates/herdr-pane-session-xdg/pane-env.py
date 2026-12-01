"""Exercise deployed-style control, PTY and agent.start with no live harness."""
import json
import os
from pathlib import Path
import shlex
import subprocess
import sys
import tempfile
import time

KEYS = ("XDG_CONFIG_HOME", "XDG_RUNTIME_DIR", "XDG_STATE_HOME")


def until(get):
    deadline = time.monotonic() + 10
    while time.monotonic() < deadline:
        value = get()
        if value:
            return value
        time.sleep(0.05)
    raise AssertionError("timed out waiting for fixture output")


def verify(mode, exec_start, client, bash, base):
    root = base / mode
    control = root / "control"
    for part in ("bin", "home", "control/herdr", "runtime/place", "state", "cwd"):
        (root / part).mkdir(parents=True)
    shell = root / "bin" / "capture"
    shell.write_text(
        f"#!{sys.executable}\n"
        "import json, os, sys, time\n"
        "path = sys.argv[1] + '.tmp'\n"
        "with open(path, 'w') as stream:\n"
        "    json.dump([dict(os.environ), sys.argv[2:]], stream)\n"
        "os.rename(path, sys.argv[1])\n"
        "if sys.argv[2:]: time.sleep(4)\n"
    )
    shell.chmod(0o755)
    (root / "bin" / "claude").symlink_to(shell)
    codex = root / "bin" / "codex-v0609"
    codex.write_text(
        f"#!{bash}\n"
        f'export CODEX_HOME={root}/codex-home\n'
        f'exec {shell} "$@"\n'
    )
    codex.chmod(0o755)
    (control / "herdr" / "config.toml").write_text(
        f'[terminal]\ndefault_shell = "{bash}"\nshell_mode = "non_login"\n'
        f'[agents]\ncodex_executables = ["{codex}"]\n'
        '[update]\nversion_check = false\nmanifest_check = false\n'
    )
    expected = {
        "custom": dict(zip(KEYS, (f"{root}/user config", f"{root}/user-run", f"{root}/user-state"))),
        "unset": {},
        "empty": {"XDG_CONFIG_HOME": "", "XDG_STATE_HOME": f"{root}/user-state"},
    }[mode]
    poison = root / "bash-env"
    poison.write_text("exit 79\n")
    manager = dict(HOME=str(root / "home"), BASH_ENV=str(poison), UNRELATED="private", **expected)
    manager["HERDR_PANE_XDG_RUNTIME_DIR"] = "forged"
    args = [
        arg.replace("/fixture", str(root)).replace("%t", str(root / "runtime")).replace(
            "${HOME}", manager["HOME"]
        )
        for arg in shlex.split(exec_start)
    ]
    socket = control / "herdr" / "sessions" / "fixture" / "herdr.sock"
    ctl = dict(
        HOME=manager["HOME"],
        XDG_CONFIG_HOME=str(control),
        XDG_RUNTIME_DIR=str(root / "runtime/place"),
        XDG_STATE_HOME=str(root / "state"),
    )

    def command(*words, env=ctl, succeed=True):
        result = subprocess.run(
            [client, "--session", "fixture", *words],
            env=env, timeout=10, capture_output=True, text=True,
        )
        if succeed:
            assert result.returncode == 0, result.stderr or result.stdout
            if result.stdout.lstrip().startswith("{"):
                return json.loads(result.stdout)["result"]
            return None
        assert result.returncode != 0, result.stdout
        return result.stdout or result.stderr

    def seen(path):
        env, argv = json.loads(path.read_text())
        assert {key: env[key] for key in KEYS if key in env} == expected, env
        assert env["HERDR_SOCKET_PATH"] == str(socket), env
        assert env["PATH"].split(":")[0] == str(root / "bin"), env
        assert "BASH_ENV" not in env and "UNRELATED" not in env, env
        assert not any(key.startswith("HERDR_PANE_XDG_") for key in env), env
        assert "HERDR_PANE_SESSION_XDG" not in env, env
        return env, argv

    with (root / "server.log").open("wb") as log:
        server = subprocess.Popen(args, env=manager, stdout=log, stderr=log, start_new_session=True)
        try:
            until(lambda: socket.is_socket() and socket.with_name("herdr-client.sock").is_socket())
            running = dict(
                item.split("=", 1)
                for item in Path(f"/proc/{server.pid}/environ").read_text().split("\0")
                if item
            )
            assert {key: running[key] for key in KEYS} == {key: ctl[key] for key in KEYS}
            assert "UNRELATED" not in running and "BASH_ENV" not in running
            command("api", "snapshot")
            command("api", "snapshot", env=dict(HOME=ctl["HOME"], **expected), succeed=False)
            for harness in ("claude", "codex"):
                pane = command(
                    "workspace", "create", "--cwd", str(root / "cwd"),
                    "--env", f"FLOW_LAUNCH_REQUEST_ID={harness}", "--no-focus",
                )["root_pane"]["pane_id"]
                before = root / f"{harness}-shell"
                command("pane", "run", pane, str(shell), str(before))
                until(before.exists)
                assert seen(before)[0]["FLOW_LAUNCH_REQUEST_ID"] == harness
                output = root / f"{harness}-agent"
                executable = ["--executable", str(codex)] if harness == "codex" else []
                if harness == "codex":
                    # An alternate absolute path to the same executable is not allowed.
                    refused = root / "bin" / "codex-unlisted"
                    refused.symlink_to(codex)
                    reply = command(
                        "agent", "start", "unlisted", "--kind", "codex", "--pane", pane,
                        "--executable", str(refused), "--", str(output), harness, succeed=False,
                    )
                    assert "agent_executable_not_allowed" in reply, reply
                    assert not output.exists()
                launch = subprocess.run(
                    [client, "--session", "fixture", "agent", "start", harness,
                     "--kind", harness, "--pane", pane, "--timeout", "3600",
                     *executable, "--", str(output), harness],
                    env=ctl, timeout=6, capture_output=True, text=True,
                )
                assert output.exists(), launch.stderr or launch.stdout
                env, argv = seen(output)
                assert argv == [harness], argv
                if harness == "codex":
                    assert env["CODEX_HOME"] == str(root / "codex-home"), env
        except Exception:
            print((root / "server.log").read_text(), file=sys.stderr)
            raise
        finally:
            if server.poll() is None:
                server.terminate()
                try:
                    server.wait(5)
                except subprocess.TimeoutExpired:
                    server.kill()
                    server.wait()
    print(f"{mode}: control endpoints and fresh Claude/Codex fixture environments passed")


with tempfile.TemporaryDirectory(prefix="sx-", dir="/tmp") as temp:
    for test_mode in ("custom", "unset", "empty"):
        verify(test_mode, *sys.argv[1:], Path(temp))
