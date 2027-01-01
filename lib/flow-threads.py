#!/usr/bin/env python3
"""A one-shot, passive Flow activity directory."""
from collections import Counter
import concurrent.futures
import dataclasses
import json
from pathlib import Path
import re
import subprocess
import sys

MAX_FRAME = 1024 * 1024
HEAD = re.compile(r"([A-Z][A-Za-z0-9]*)\.")


class Unavailable(ValueError):
    """A source cannot establish the fact being read."""


@dataclasses.dataclass(frozen=True)
class Variant:
    name: str
    value: object


class Datom:
    """Read one translator reply with nested strings and variants intact."""

    def __init__(self, text):
        self.text = text
        self.at = 0

    def whitespace(self):
        while self.at < len(self.text) and self.text[self.at].isspace():
            self.at += 1

    def node(self, depth=0):
        self.whitespace()
        if depth > 128 or self.at == len(self.text):
            raise Unavailable("incomplete Datom or nesting limit")
        start = self.at
        glyph = self.text[start]
        if glyph in "{[":
            close = "}" if glyph == "{" else "]"
            self.at += 1
            values = []
            while True:
                self.whitespace()
                if self.at == len(self.text):
                    raise Unavailable("unclosed Datom container")
                if self.text[self.at] == close:
                    self.at += 1
                    return tuple(values) if glyph == "{" else values
                values.append(self.node(depth + 1))
        if glyph == "«":
            self.at += 1
            nest, parts = 1, []
            while self.at < len(self.text):
                current = self.text[self.at]
                self.at += 1
                if current == "\\" and self.text[self.at:self.at + 1] in {"«", "»", "\\"}:
                    current = self.text[self.at]
                    self.at += 1
                elif current == "«":
                    nest += 1
                elif current == "»":
                    nest -= 1
                    if not nest:
                        return "".join(parts)
                parts.append(current)
            raise Unavailable("unclosed Datom string")
        head = HEAD.match(self.text, start)
        if head:
            self.at = head.end()
            return Variant(head[1], self.node(depth + 1))
        while self.at < len(self.text):
            glyph = self.text[self.at]
            if glyph.isspace() or glyph in "{}[]«»":
                break
            self.at += 1
        if self.at == start:
            raise Unavailable("unexpected Datom delimiter")
        return self.text[start:self.at]

    def opening(self, name):
        result = self.node()
        self.whitespace()
        if self.at != len(self.text) or not isinstance(result, Variant) or result.name != name:
            raise Unavailable(f"expected {name} opening frame")
        return result.value


def reply(clients, query, name):
    text = subprocess.run([clients / "flow", query], capture_output=True, timeout=5,
                          check=True).stdout
    if len(text) > MAX_FRAME:
        raise Unavailable("reply too large")
    return Datom(text.decode("utf-8")).opening(name)


def index(rows):
    """MetaflowsWithIds is a snapshot, not the opening of a subscription."""
    if not isinstance(rows, list):
        raise Unavailable("expected an address list")
    result = {}
    for row in rows:
        if not isinstance(row, tuple) or len(row) != 2 or not isinstance(row[0], tuple):
            raise Unavailable("invalid listing")
        address, state = row
        if len(address) != 2 or not all(isinstance(part, str) and re.fullmatch(
                r"[A-Za-z][A-Za-z0-9]*", part) for part in address) or address in result:
            raise Unavailable("invalid or duplicate address")
        if state == "Asleep":
            result[address] = None
        elif (isinstance(state, Variant) and state.name == "Awake"
              and isinstance(state.value, str) and re.fullmatch(r"[a-f0-9]{6,32}", state.value)):
            result[address] = state.value
        else:
            raise Unavailable("unknown seat state")
    return result


def some(item):
    if item == "None":
        return None
    if not isinstance(item, Variant) or item.name != "Some":
        raise Unavailable("invalid option")
    return item.value


def detail(row, address, seat):
    if not isinstance(row, tuple) or len(row) != 9 or some(row[1]) != address:
        raise Unavailable("unmatched declaration")
    conf, current = row[2], some(row[4])
    if not isinstance(conf, tuple) or len(conf) != 7:
        raise Unavailable("invalid Flow configuration")
    purpose = some(conf[2])
    if purpose is not None and not isinstance(purpose, str):
        raise Unavailable("invalid purpose")
    # The seat could have been refreshed between the listing and its Read.
    if current is None and seat is None:
        return purpose, "asleep", None
    if not isinstance(current, tuple) or len(current) != 8 or current[0] != seat or not seat:
        return purpose, "unknown", None
    return purpose, "unknown", current[2]


def agents(clients):
    try:
        data = subprocess.run([clients / "herdr", "agent", "list"], capture_output=True,
                              check=True, timeout=3).stdout
        if len(data) > MAX_FRAME:
            return []
        frame = json.loads(data)["result"]
        return frame["agents"] if frame["type"] == "agent_list" and isinstance(frame["agents"], list) else []
    except (OSError, ValueError, KeyError, TypeError, subprocess.SubprocessError):
        return []


def activity(seat, pane, snapshot):
    # Use both identities. A busy pane can outlive the thread that once owned it.
    matches = [agent for agent in snapshot if isinstance(agent, dict)
               and agent.get("name") == "flow-" + seat and agent.get("pane_id") == pane]
    if len(matches) != 1:
        return "unknown"
    status = matches[0].get("agent_status")
    if status == "working":
        return "acting"
    if status in ("idle", "done"):
        return "resting"
    return "unknown"


def directory(clients):
    rows = index(reply(clients, "MetaflowsWithIds", "ListedWithIds"))
    counts = Counter(value for value in rows.values() if value)

    def describe(address):
        try:
            return detail(reply(clients, "Read.{ " + " ".join(address) + " }", "Permaflow"),
                          address, rows[address])
        except (OSError, ValueError, subprocess.SubprocessError):
            return None, "unknown", None

    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
        answers = {address: pool.submit(describe, address) for address in rows}
        snapshot = agents(clients)
        for address, future in sorted(answers.items()):
            purpose, status, pane = future.result()
            seat = rows[address]
            if pane and counts[seat] == 1:
                status = activity(seat, pane, snapshot)
            yield " ".join(address), status, purpose


def one_line(text):
    return "".join(glyph if glyph.isprintable() or glyph == " " else ascii(glyph)[1:-1] for glyph in text)


def main():
    if len(sys.argv) != 2:
        print("usage: flow-threads", file=sys.stderr)
        return 2
    try:
        for name, status, purpose in directory(Path(sys.argv[1])):
            print(f"{name} — {status} — {one_line(purpose) if purpose else '(no purpose)'}")
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        print(f"flow-threads: directory unavailable: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
