"""Read the compact Observed vector from the matched CLI, or fail closed."""

import collections
import json
import re
import subprocess
import sys

TOKEN = re.compile(r'\s*(«(?:\\[\\»]|\\(?![\\»])|[^\\»])*»|[^\s{}\[\]<>();«»]+|[{}\[\]])')
PUNCTUATION = frozenset("{}[]")


def lock_snapshot(text):
    tokens = collections.deque()
    text = text.strip()
    cursor = 0
    while cursor < len(text):
        matched = TOKEN.match(text, cursor)
        if not matched:
            raise ValueError("invalid token in Orchestrate lock snapshot")
        tokens.append(matched[1])
        cursor = matched.end()

    def take(expected=None):
        if not tokens:
            raise ValueError("truncated Orchestrate lock snapshot")
        token = tokens.popleft()
        if expected is not None and token != expected:
            raise ValueError(f"expected {expected!r} in Orchestrate lock snapshot")
        return token

    def atom():
        token = take()
        if token in PUNCTUATION:
            raise ValueError("expected an atom in Orchestrate lock snapshot")
        if token.startswith("«"):
            return re.sub(r'\\([\\»])', r'\1', token[1:-1])
        return token

    take("Observed.")
    take("[")
    locks = []
    while tokens and tokens[0] != "]":
        take("{")
        lock_id = take()
        if not re.fullmatch(r"[1-9][0-9]*", lock_id):
            raise ValueError("invalid LockId in Orchestrate lock snapshot")
        name = atom()
        holder = atom()
        take("[")
        paths = []
        while tokens and tokens[0] != "]":
            paths.append(atom())
        take("]")
        reason = atom()
        take("}")
        locks.append({"id": lock_id, "name": name, "holder": holder, "paths": paths, "reason": reason})
    take("]")
    if tokens:
        raise ValueError("trailing data after Orchestrate lock snapshot")
    return locks


if __name__ == "__main__":
    reply = subprocess.check_output([sys.argv[1], "Observe"], text=True)
    json.dump(lock_snapshot(reply), sys.stdout)
    print()
