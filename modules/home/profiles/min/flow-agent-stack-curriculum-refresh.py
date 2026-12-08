import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys


def require(test, subject, reason):
    if not test:
        raise ValueError((str(subject), reason))


def run():
    path = Path(os.environ["CURRICULUM_B_REFRESH_DATA"])
    raw = path.read_bytes()
    approved = os.environ["CURRICULUM_B_REFRESH_SHA"]
    require(hashlib.sha256(raw).hexdigest() == approved, path, "manifest-sha256")
    data = json.loads(raw)
    state = Path(data["state"])
    parent = state / "context"
    home = Path(data["home"])
    require(path.parent == state and all(p.resolve(strict=True) == p and p.is_dir()
            and p.stat().st_uid == os.getuid() and p.stat().st_mode & 0o777 == 0o700
            for p in (state, parent, home)), state, "private-root")
    action = sys.argv[1:]
    require(action in ([], ["seed"]), state, "action")
    seed = bool(action)
    branch = data["branch"]
    ref = f"refs/heads/{branch}"
    git_env = {"HOME": str(home), "GIT_CONFIG_GLOBAL": "/dev/null",
               "GIT_CONFIG_NOSYSTEM": "1", "GIT_TERMINAL_PROMPT": "0",
               "GIT_SSL_CAINFO": data["ca"], "GIT_NO_REPLACE_OBJECTS": "1"}
    prefix = [data["git"], "-c", "credential.helper=", "-c", "core.hooksPath=/dev/null",
              "-c", "protocol.file.allow=never"]
    timeout = data["seed_timeout_seconds" if seed else "timeout_seconds"]

    def git(*args, root=None, check=True):
        r = subprocess.run(prefix + (["-C", str(root)] if root else []) + list(args),
                           cwd=state, env=git_env, capture_output=True, timeout=timeout)
        require(not check or r.returncode == 0, root or args[0],
                ("git-command", args[0], r.returncode))
        return r.stdout.decode().strip() if check else r.returncode

    def managed(root, origin):
        require(root.resolve(strict=True) == root and root.is_dir()
                and (root/".git").is_dir() and not (root/".git").is_symlink()
                and root.stat().st_uid == os.getuid(), root, "not-managed")
        require(git("remote", "get-url", "--all", "origin", root=root) == origin
                and git("symbolic-ref", "-q", "HEAD", root=root) == ref, root, "origin-or-branch")
        require(not git("status", "--porcelain", "--untracked-files=all", "--ignored=matching",
                        "--ignore-submodules=none", root=root), root, "dirty")
        return git("rev-parse", "--verify", "HEAD", root=root)

    os.umask(0o077)
    lock = os.open(state / data["lock_file"], os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW, 0o600)
    with os.fdopen(lock, "rb") as guard:
        fcntl.flock(guard, fcntl.LOCK_EX)
        marker = state / data["mode_file"]
        advance = os.path.lexists(marker)
        if advance:
            require(not marker.is_symlink() and marker.is_file()
                    and marker.read_text().strip() == approved, marker, "advance-marker")
        pending = []
        for name, origin, initial in data["sources"]:
            root = parent / name
            require(root.parent == parent and re.fullmatch(r"[0-9a-f]{40}", initial)
                    and origin.startswith("https://"), root, "source")
            if seed:
                require(not os.path.lexists(root), root, "expected-absent")
                found = git("ls-remote", "--exit-code", origin, ref).split()
                require(found == [initial, ref], root, ("initial-tip-changed", found))
                continue
            previous = managed(root, origin)
            if not advance:
                require(previous == initial, root, ("initial-head", initial, previous))
                continue
            git("fetch", "--quiet", "--no-tags", "--refmap=", "origin", ref, root=root)
            fetched = git("rev-parse", "--verify", "FETCH_HEAD^{commit}", root=root)
            if previous != fetched:
                require(git("merge-base", "--is-ancestor", previous, fetched,
                            root=root, check=False) == 0, root, ("not-fast-forward", previous, fetched))
                pending.append((root, origin, fetched))
        if seed:
            for name, origin, initial in data["sources"]:
                root = parent / name
                git("clone", "--quiet", "--depth", "1", "--no-tags", "--single-branch",
                    "--branch", branch, "--", origin, str(root))
                actual = managed(root, origin)
                require(actual == initial, root, ("initial-tip-changed", actual))
                print(name, actual, flush=True)
        else:
            for root, origin, fetched in pending:
                git("merge", "--quiet", "--ff-only", "--no-overwrite-ignore", fetched, root=root)
                require(managed(root, origin) == fetched, root, "readback")


if __name__ == "__main__":
    try:
        run()
    except (ValueError, OSError, KeyError, subprocess.SubprocessError) as error:
        print(f"B Curriculum refresh refused: {error}", file=sys.stderr)
        sys.exit(1)
