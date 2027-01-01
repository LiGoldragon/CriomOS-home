"""Retire this Flow's ended Claude Remote Control rows."""
import argparse
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import re
import select
import shutil
import signal
import subprocess
import tempfile
import time
import uuid

from flow_threads import Datom, Unavailable, Variant

FLOW_ID = r"[a-z0-9]+"
BIRTH = re.compile(rf"flow-nexus: flow ({FLOW_ID}) refreshed; its successor ({FLOW_ID}) runs; its reap is pending: .+")
ROW = re.compile(r"cse_[A-Za-z0-9]+")
LINK = re.compile(r"claude\.ai/code/(session_[A-Za-z0-9]+)")


def value(item, name):
    if not isinstance(item, Variant) or item.name != name:
        raise Unavailable(f"expected {name}")
    return item.value


def address(fields):
    if (not isinstance(fields, tuple) or len(fields) != 3
            or not all(re.fullmatch(r"[A-Za-z][A-Za-z0-9]*", x) for x in fields)):
        raise Unavailable("unexpected Flow address")
    return "{ " + " ".join(fields) + " }"


def call(command, *args, timeout):
    return subprocess.run([command, *args], capture_output=True, text=True, check=True, timeout=timeout).stdout


def gone(cfg, flow):
    # Observe.Agent is a subscription for a running seat; read only its
    # opening frame. Unknown is not a recorded end.
    with subprocess.Popen([cfg["flow"], f"Observe.Agent.{flow}"], stdout=subprocess.PIPE,
                          stderr=subprocess.DEVNULL, text=True) as child:
        try:
            ready, _, _ = select.select([child.stdout], [], [], cfg["querySeconds"])
            if not ready:
                raise Unavailable("seat observation timed out")
            return Datom(child.stdout.readline()).opening("AgentObserved") == (flow, "Gone")
        finally:
            if child.poll() is None:
                child.kill()


def current(cfg, addr):
    data = call(cfg["meta"], "Inspect." + addr, timeout=cfg["querySeconds"])
    if data.strip() == "InspectRejected":
        log(addr, "InspectRejected")
        return None
    meta, binding, _, _, _, _ = Datom(data).opening("Inspected")
    own, standing, past, pending = meta
    if address(own) != addr or not isinstance(standing, Variant) or standing.name != "Awake":
        return None
    if pending:
        return None
    node = value(binding[0], "Some")
    if node[0] != standing.value or node[2] != "Claude" or node[-1] != "Active":
        return None
    return node[0], node[1], past


def movements(cfg):
    # A Refresh receipt can date a replacement. A Start does not have it.
    journal = subprocess.run([cfg["journalctl"], "--user", "--unit", cfg["flowUnit"],
                              "--no-pager", "--output=json", "--output-fields=MESSAGE",
                              "--grep=refreshed; its successor .* runs; its reap is pending:"],
                             capture_output=True, text=True, timeout=cfg["querySeconds"])
    if journal.returncode == 1 and not journal.stdout and not journal.stderr:
        return []
    journal.check_returncode()
    moves = []
    for line in journal.stdout.splitlines():
        entry = json.loads(line)
        if hit := BIRTH.fullmatch(entry["MESSAGE"]):
            moves.append((*hit.groups(), int(entry["__REALTIME_TIMESTAMP"]) / 1_000_000))
    return moves


def native(cfg, flow):
    data = call(cfg["meta"], f"ReadEvents.{flow}", timeout=cfg["querySeconds"])
    got, events = Datom(data).opening("EventsRead")
    if got != flow:
        return None
    starts = [e.value for e in events if isinstance(e, Variant) and e.name == "Started"]
    if "None" in starts:
        return None
    starts = [value(start, "Some") for start in starts]
    # A restart of the same native session is fine; a different or
    # unreported native identity is not a row we can name.
    if not starts or len(set(starts)) != 1:
        return None
    session = starts[0]
    try:
        if str(uuid.UUID(session)) != session:
            return None
    except ValueError:
        return None  # A different native harness, not a Claude row.
    pending = False
    for event in events:
        if not isinstance(event, Variant):
            continue
        if event.name == "PromptSubmitted":
            pending = True
        elif event.name == "Stopped":
            stopped, _, background = event.value
            if stopped == Variant("Some", session):
                pending = bool(background)
    return session, pending


def running_sessions(cfg):
    processes = call(cfg["ps"], "-ww", "-eo", "args=", timeout=cfg["querySeconds"])
    return set(re.findall(r"(?:^|\s)(?:--session-id|--resume|-r)[ =]([0-9a-f-]{36})(?=\s|$)", processes))


def locally_running(cfg, session):
    return session in running_sessions(cfg)


def bridge(projects, session):
    files = list(projects.glob(f"*/{session}.jsonl"))
    if len(files) != 1:
        return None, None
    path = files[0]
    last = None
    with path.open() as stream:
        for line in stream:
            if "bridge-session" not in line:
                continue
            record = json.loads(line)
            if record.get("type") == "bridge-session" and record.get("sessionId") == session:
                last = record
    if (not last or not ROW.fullmatch(last.get("bridgeSessionId") or "")
            or not all(last.get(k) for k in ("ownerAccountUuid", "ownerOrganizationUuid"))):
        return path, None
    return path, last


def transcript_activity(path, session):
    """A recent native record dates activity; a final answer must follow its prompt."""
    activity = None
    parents, prompts, final = {}, set(), []
    with path.open() as stream:
        for position, line in enumerate(stream):
            record = json.loads(line)
            if record.get("sessionId", record.get("session_id")) != session or record.get("isSidechain"):
                continue
            if stamp := record.get("timestamp"):
                at = datetime.fromisoformat(stamp)
                if at.tzinfo is None:
                    raise Unavailable("native activity has no timezone")
                activity = max(activity or 0, at.timestamp())
            node = record.get("uuid")
            if node:
                parents[node] = position, record.get("parentUuid")
            message = record.get("message") or {}
            content = message.get("content")
            kind = record.get("type")
            text = (isinstance(content, str) and bool(content.strip()) or isinstance(content, list)
                    and any(isinstance(part, dict) and part.get("type") == "text"
                            and (part.get("text") or "").strip() for part in content))
            attachment = isinstance(content, list) and any(
                isinstance(part, dict) and part.get("type") in {"image", "document"} for part in content
            )
            if kind == "user" and (text or attachment):
                if record.get("isCompactSummary") and record.get("isVisibleInTranscriptOnly"):
                    continue
                if (record.get("origin") or {}).get("kind") == "task-notification" and record.get("promptSource") == "system":
                    continue
                if not node:
                    raise Unavailable("native prompt has no identity")
                prompts.add(node)
            elif (kind == "assistant" and node and text and message.get("stop_reason") == "end_turn"
                  and not record.get("isApiErrorMessage")):
                final.append((position, record.get("parentUuid")))
    answered = set()
    for position, node in final:
        while node and node not in answered:
            parent = parents.get(node)
            if not parent or parent[0] >= position:
                break
            answered.add(node)
            position, node = parent
    return activity, bool(prompts - answered)


def file_stamp(stat):
    return stat.st_dev, stat.st_ino, stat.st_size, stat.st_mtime_ns, stat.st_ctime_ns


def log(flow, outcome, attempt=None):
    print(json.dumps({"flow": flow, "outcome": outcome, **({"attempt": attempt} if attempt else {})}), flush=True)


def save(path, state):
    with tempfile.NamedTemporaryFile(mode="w", dir=path.parent, delete=False) as out:
        json.dump(state, out)
        out.flush()
        os.fsync(out.fileno())
    os.replace(out.name, path)
    fd = os.open(path.parent, os.O_RDONLY | os.O_DIRECTORY)
    try:
        os.fsync(fd)
    finally:
        os.close(fd)


def archive_local(path):
    directory = path.with_suffix("")
    marker = directory / "archived.json"
    if marker.exists() and json.loads(marker.read_text()).get("archived") is True:
        return
    directory.mkdir(mode=0o700, exist_ok=True)
    save(marker, {"archived": True, "at": datetime.now(timezone.utc).isoformat(), "by": "flow"})


def carrier(cfg, bridge_record):
    """Only close after Claude confirms it took up the requested row."""
    row = bridge_record["bridgeSessionId"].replace("cse_", "session_", 1)
    session, user, assistant = (str(uuid.uuid4()) for _ in range(3))
    projects = Path(cfg["projects"])
    # Claude runs in the configured, already trusted directory. Its trust
    # prompt is never answered by the sweep. Only the socket and debug file
    # need a per-attempt runtime directory.
    cwd = Path(cfg["carrierDirectory"]).resolve(strict=True)
    if not cwd.is_dir():
        raise Unavailable("carrier directory is unavailable")
    profile = projects / re.sub(r"[^A-Za-z0-9]", "-", str(cwd))
    profile.mkdir(mode=0o700, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=cfg.get("scratch", os.environ.get("RUNTIME_DIRECTORY"))) as tmp:
        runtime = Path(tmp)
        transcript, debug = profile / f"{session}.jsonl", runtime / "debug.log"
        base = {"sessionId": session, "cwd": str(cwd), "isSidechain": False, "userType": "external",
                "entrypoint": "cli", "timestamp": datetime.now(timezone.utc).isoformat(),
                "version": cfg["transcriptVersion"]}
        records = [
            dict(base, parentUuid=None, type="user", uuid=user,
                 message={"role": "user", "content": "Archive carrier."}),
            dict(base, parentUuid=user, type="assistant", uuid=assistant,
                 message={"role": "assistant", "model": cfg["model"], "id": f"msg_{assistant}",
                          "type": "message", "content": [{"type": "text", "text": "Ready."}],
                          "stop_reason": "end_turn", "usage": {"input_tokens": 1, "output_tokens": 1}}),
            {**bridge_record, "sessionId": session, "lastSequenceNum": 0},
        ]
        tmux = [cfg["tmux"], "-f", os.devnull, "-S", str(runtime / "tmux")]
        target = "=carrier:"
        def tm(*args, check=True):
            return subprocess.run([*tmux, *args], capture_output=True, text=True,
                                  timeout=cfg["querySeconds"], check=check).stdout
        def evidence():
            return debug.read_text(errors="replace") if debug.exists() else ""
        def wait_for(observe):
            until = time.monotonic() + cfg["carrierSeconds"]
            while time.monotonic() < until:
                if found := observe():
                    return found
                time.sleep(cfg["pollSeconds"])
            return None
        def attached():
            pane = tm("capture-pane", "-p", "-t", target, check=False)
            if "Trust this folder?" in pane:
                return "trust-unconfirmed"
            return set(LINK.findall(pane)) if "remote-control is active" in pane else set()
        pane_pid = None
        owned_transcript = False
        try:
            with transcript.open("x") as stream:
                owned_transcript = True
                stream.writelines(json.dumps(r) + "\n" for r in records)
            pane_pid = int(tm(
                "new-session", "-d", "-s", "carrier", "-P", "-F", "#{pane_pid}",
                "-x", str(cfg["columns"]), "-y", str(cfg["lines"]), "-c", str(cwd), cfg["env"], "-u", "CLAUDECODE",
                "-u", "CLAUDE_CODE_SESSION_ID", "-u", "CLAUDE_CODE_CHILD_SESSION",
                "-u", "CLAUDE_CODE_SESSION_KIND", "-u", "CLAUDE_CODE_ENTRYPOINT",
                "DISABLE_AUTOUPDATER=1", cfg["claude"], "--resume", session,
                "--remote-control", "--model", cfg["model"], "--permission-mode", "default",
                "--strict-mcp-config", "--tools", "", "--setting-sources", "local", "--debug-file", str(debug),
            ))
            found = wait_for(attached)
            if found == "trust-unconfirmed":
                return found
            if found != {row} or attached() != {row}:
                if found:
                    return "wrong-row"
                if re.search(r"\b403\b", evidence()):
                    return "provider-refused-403"
                return "attachment-unconfirmed"
            tm("send-keys", "-t", target, "-l", "/exit")
            time.sleep(cfg["pollSeconds"])
            tm("send-keys", "-t", target, "Enter")
            codes = wait_for(lambda: re.findall(r"Torn down \(archive=(\w+)\)", evidence()))
            return "archived" if codes == ["200"] else "archive-unconfirmed"
        finally:
            # Only this private pane. A mismatched attachment must not
            # receive /exit (or a graceful hangup) as a cleanup action.
            try:
                if pane_pid is not None:
                    still = tm("display-message", "-p", "-t", target, "#{pane_pid}", check=False).strip()
                    if still == str(pane_pid):
                        try:
                            os.kill(pane_pid, signal.SIGKILL)
                        except ProcessLookupError:
                            pass
            finally:
                try:
                    tm("kill-server", check=False)
                finally:
                    if owned_transcript:
                        transcript.unlink(missing_ok=True)
                        if transcript.with_suffix("").is_dir():
                            shutil.rmtree(transcript.with_suffix(""))


def sweep(cfg, state, persist, clock, target=None, dry=False, archive=carrier):
    moves = movements(cfg)
    replaced = {}
    for old, _, at in moves:
        replaced[old] = max(replaced.get(old, 0), at)
    flows, rows = state["flows"], state["rows"]
    failed = False
    directory = Datom(call(cfg["meta"], "Faculties", timeout=cfg["querySeconds"])).opening("FacultyDirectory")
    projects = Path(cfg["projects"])
    for entry in directory[0]:
        addr = address(entry[1])
        try:
            standing = current(cfg, addr)
        except (OSError, ValueError, subprocess.SubprocessError) as error:
            log(addr, type(error).__name__)
            failed = True
            continue
        if not standing:
            continue
        successor, current_session, past = standing
        for flow in past:
            if (target and flow != target) or flow == successor:
                continue
            if flow in replaced and replaced[flow] < state["enrolledAt"]:
                continue
            old = flows.get(flow, {})
            try:
                if not gone(cfg, flow):
                    if flow in flows:
                        flows.pop(flow)
                        persist()
                    continue
                binding = native(cfg, flow)
                if not binding:
                    continue
                session, pending = binding
                if session == current_session or pending:
                    continue
                path, row = bridge(projects, session)
                if path is None:
                    continue
                checked = path.stat()
                if flow not in replaced and checked.st_mtime < state["enrolledAt"]:
                    continue
                # Independently prove local native activity after enrolment
                # for a TakeDown followed by Start. Do not use mtime as proof.
                activity, unanswered = transcript_activity(path, session)
                if unanswered or (flow not in replaced and (activity or 0) < state["enrolledAt"]):
                    continue
                # No action on the first certified Gone: Flow's observation
                # has no clock. This records an upper bound on the end time.
                if old.get("session") != session:
                    flows[flow] = {"session": session, "goneBy": clock()}
                    persist()
                    log(flow, "gone-recorded")
                    continue
                if clock() - old["goneBy"] <= cfg["minimumAgeSeconds"]:
                    continue
                if row:
                    key = row["bridgeSessionId"]
                    prior = rows.get(key, {})
                    if prior.get("standing") in {"archived", "unconfirmed"}:
                        continue
                    # The unversioned carrier did not send a close for these
                    # rows. Do not charge its failures to the declared carrier.
                    attempts = prior.get("attempts", 0)
                    if prior.get("standing") == "failed-before-close" and "carrierRevision" not in prior:
                        attempts = 0
                    if attempts >= cfg["maximumAttempts"]:
                        continue
                    _, active = bridge(projects, current_session)
                    if active and key == active["bridgeSessionId"]:
                        log(flow, "successor-shares-row")
                        continue
                if not gone(cfg, flow):
                    flows.pop(flow)
                    persist()
                    continue
                if current(cfg, addr) != standing:
                    continue
                live = running_sessions(cfg)
                if session in live:
                    log(flow, "local-process-still-running")
                    continue
                if row and any((active := bridge(projects, s)[1]) and active["bridgeSessionId"] == key for s in live):
                    log(flow, "local-process-shares-row")
                    continue
                if file_stamp(path.stat()) != file_stamp(checked):
                    log(flow, "native-transcript-changed")
                    continue
                if dry:
                    log(flow, "would-archive" if row else "would-mark-local")
                    continue
                archive_local(path)
                if not row:
                    if not old.get("noRow"):
                        old["noRow"] = True
                        persist()
                        log(flow, "local-only-no-row")
                    continue
                attempt = attempts + 1
                # A crash after dispatch, or a close without a confirmed
                # result, must not take up a possibly archived row again.
                rows[key] = {"attempts": attempt, "standing": "unconfirmed",
                             "carrierRevision": cfg["carrierRevision"]}
                persist()
                outcome = archive(cfg, row)
                if outcome == "archived":
                    rows[key]["standing"] = "archived"
                elif outcome in {"provider-refused-403", "attachment-unconfirmed", "wrong-row", "trust-unconfirmed"}:
                    rows[key]["standing"] = "failed-before-close"
                failed |= outcome != "archived"
                persist()
                log(flow, outcome, attempt)
            except (OSError, ValueError, subprocess.SubprocessError) as error:
                log(flow, type(error).__name__)
                failed = True
    return int(failed)


def enrol(path, clock):
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    if not path.exists():
        save(path, {"enrolledAt": clock(), "flows": {}, "rows": {}})


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--config", type=Path, required=True)
    parser.add_argument("--initialise", action="store_true")
    parser.add_argument("--only")
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()
    cfg = json.loads(args.config.read_text())
    path = Path(cfg["state"])
    if args.initialise:
        enrol(path, time.time)
        return
    state = json.loads(path.read_text())
    return sweep(cfg, state, (lambda: None) if args.dry_run else (lambda: save(path, state)),
                 time.time, args.only, args.dry_run)


if __name__ == "__main__":
    raise SystemExit(main())
