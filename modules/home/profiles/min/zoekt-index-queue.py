"""Sweep the published queue while the caller owns drain.lock."""

import json
import os
import shutil
import sys


def missing_repository(request_directory):
    try:
        with open(os.path.join(request_directory, "request.json"), encoding="utf-8") as source:
            request = json.load(source)
        repository = request.get("repository") if isinstance(request, dict) else None
        if not isinstance(repository, str) or not os.path.isabs(repository) or "\0" in repository:
            raise ValueError("request has no absolute repository path")
    except (ValueError, OSError) as error:
        print(f"ZoektQueue.RepositoryUnknown {request_directory!r}: {error}", file=sys.stderr)
        return None

    try:
        os.stat(repository)
    except FileNotFoundError:
        return repository
    except (ValueError, OSError) as error:
        print(f"ZoektQueue.RepositoryUnknown {repository!r}: {error}", file=sys.stderr)
    return None


def sweep(queue_directory):
    ready = []
    removed = 0
    first_missing = None
    with os.scandir(queue_directory) as entries:
        for entry in entries:
            if entry.name.startswith(".") or not entry.is_dir(follow_symlinks=False):
                continue
            missing = missing_repository(entry.path)
            if missing is None:
                ready.append(os.fsencode(entry.path))
                continue
            try:
                shutil.rmtree(entry.path)
            except OSError as error:
                print(f"ZoektQueue.DiscardFailed {entry.path!r}: {error}", file=sys.stderr)
                continue
            removed += 1
            if first_missing is None:
                first_missing = missing

    if removed:
        print(
            f"ZoektQueue.DiscardedMissingRepositories count={removed} example={first_missing!r}",
            file=sys.stderr,
        )
    # Complete the sweep before offering any transport work: a retained
    # request can block the drain, but must not block these removals.
    for request in sorted(ready):
        sys.stdout.buffer.write(request + b"\0")


if __name__ == "__main__":
    sweep(sys.argv[1])
