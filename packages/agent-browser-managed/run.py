"""Managed disposable agent-browser entry and the Chrome launch boundary."""
import json
import os
from pathlib import Path
import re
import signal
import stat
import subprocess
import sys
import tempfile


class BrowserError(Exception):
    pass


def require(condition, message):
    if not condition:
        raise BrowserError(message)


def private_directory(path):
    path.mkdir(mode=0o700, exist_ok=True)
    information = path.lstat()
    require(stat.S_ISDIR(information.st_mode) and information.st_uid == os.getuid()
            and stat.S_IMODE(information.st_mode) == 0o700, f"not a private browser directory: {path}")
    return path


def start_chrome(policy, arguments):
    temp = Path(os.environ["TMPDIR"])
    profiles = []
    other_arguments = []
    for argument in arguments:
        if argument.startswith("--user-data-dir="):
            profiles.append(Path(argument.split("=", 1)[1]))
        else:
            other_arguments.append(argument)
    require(len(profiles) == 1, "Chrome launch must have exactly one disposable profile")
    profile = profiles[0]
    require(profile.is_absolute() and profile.parent == temp
            and re.fullmatch(r"agent-browser-chrome-[0-9a-f-]+", profile.name),
            "Chrome launch did not select a disposable profile")
    information = profile.lstat()
    require(stat.S_ISDIR(information.st_mode) and information.st_uid == os.getuid()
            and not information.st_mode & 0o077, "Chrome profile is not private")
    for argument in policy["chromeRequiredArguments"]:
        require(other_arguments.count(argument) == 1, f"required Chrome launch argument: {argument}")
    fixed = set(policy["chromeRequiredArguments"] + policy["chromeExactArguments"])
    for argument in other_arguments:
        require(argument in fixed or any(re.fullmatch(pattern, argument) for pattern in policy["chromePatterns"]),
                f"Chrome launch argument is outside the managed configuration: {argument.split('=', 1)[0]}")
    os.execv(policy["chrome"], [policy["chrome"], *arguments])


def validate_cli(policy, arguments):
    options = policy["cliArguments"]
    command = None
    positionals = []
    pending_value = False
    for argument in arguments:
        if argument.startswith("-"):
            option, equal, _ = argument.partition("=")
            require(not pending_value and option in options, f"unsupported managed browser option: {option}")
            require(not equal or options[option], f"browser option does not take a value: {option}")
            pending_value = options[option] and not equal
        elif pending_value:
            pending_value = False
        elif command is None:
            command = argument
        else:
            positionals.append(argument)
    require(not pending_value, "missing browser option value")
    require(command is None or command in policy["commands"], f"unsupported managed browser command: {command}")
    if command == "session":
        require(positionals in (["list"], ["id"]), "only session identity or listing is available")


def owned_environment(root, policy, launcher, cli):
    home = private_directory(root / "home")
    profiles = private_directory(root / "profile")
    sockets = private_directory(root / "run")
    proxy_suffix = policy["inheritedProxyEnvironmentSuffix"]
    environment = {
        key: value
        for key, value in os.environ.items()
        if not key.startswith("AGENT_BROWSER_") and not key.casefold().endswith(proxy_suffix)
    }
    if cli and os.environ.get("AGENT_BROWSER_SESSION"):
        environment["AGENT_BROWSER_SESSION"] = os.environ["AGENT_BROWSER_SESSION"]
    if os.environ.get("DISPLAY") and "XAUTHORITY" not in os.environ:
        environment["XAUTHORITY"] = str(Path.home() / ".Xauthority")
    for key, path in {
        "HOME": home,
        "XDG_CONFIG_HOME": home / "config",
        "XDG_DATA_HOME": home / "data",
        "XDG_STATE_HOME": home / "state",
        "XDG_CACHE_HOME": home / "cache",
        "TMPDIR": profiles,
        "AGENT_BROWSER_CONFIG": policy["config"],
        "AGENT_BROWSER_EXECUTABLE_PATH": launcher,
        "AGENT_BROWSER_SOCKET_DIR": sockets,
    }.items():
        environment[key] = str(path)
    environment["AGENT_BROWSER_NO_VERSION_CHECK"] = "1"
    return environment


def serve_mcp(policy, launcher, root, arguments):
    with tempfile.TemporaryDirectory(prefix="m-", dir=root) as temporary:
        environment = owned_environment(Path(temporary), policy, launcher, cli=False)
        child = subprocess.Popen([policy["agent"], *arguments], env=environment)
        for signum in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
            signal.signal(signum, lambda number, _frame: child.send_signal(number) if child.poll() is None else None)
        try:
            return child.wait()
        finally:
            socket_directory = Path(environment["AGENT_BROWSER_SOCKET_DIR"])
            for sockets in [socket_directory, *socket_directory.glob("namespaces/*/run")]:
                result = subprocess.run(
                    [policy["agent"], "close", "--all"],
                    env=environment | {"AGENT_BROWSER_SOCKET_DIR": str(sockets)},
                    stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, timeout=20, check=False,
                )
                require(result.returncode == 0, "agent-browser did not close the disposable sessions")


def run(policy, launcher, arguments):
    runtime = Path(os.environ["XDG_RUNTIME_DIR"])
    require(runtime.is_absolute(), "XDG_RUNTIME_DIR must be absolute")
    private_directory(runtime)
    root = private_directory(runtime / policy["runtimeName"])
    if arguments == policy["mcpArguments"]:
        return serve_mcp(policy, launcher, root, arguments)
    validate_cli(policy, arguments)
    environment = owned_environment(private_directory(root / "cli"), policy, launcher, cli=True)
    os.execve(policy["agent"], [policy["agent"], *arguments], environment)


if __name__ == "__main__":
    try:
        os.umask(0o077)
        configuration, launcher, entry, *arguments = sys.argv[1:]
        policy = json.loads(Path(configuration).read_bytes())
        if entry == "chrome":
            start_chrome(policy, arguments)
        else:
            sys.exit(run(policy, launcher, arguments))
    except (BrowserError, OSError, KeyError, subprocess.SubprocessError) as error:
        print(f"agent-browser: {error}", file=sys.stderr)
        sys.exit(1)
