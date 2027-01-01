import contextlib
import io
import json
from datetime import datetime, timezone
import re
import shutil
import subprocess
import sys
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from sweep import carrier, enrol, sweep

OLD = "old000"
NEW = "new000"
OLD_SESSION = "aaaaaaaa-0000-0000-0000-000000000000"
NEW_SESSION = "bbbbbbbb-0000-0000-0000-000000000000"
ADDRESS = "{ Psyche instance Opus }"
MISSING_ADDRESS = "{ Psyche missing Opus }"
DIRECTORY = "FacultyDirectory.{ [ { abcd " + ADDRESS + " { Design Instance } [] Opus None } ] }"
ROW = "cse_fake0"


class SweepTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.projects = Path(tmp.name)
        self.cfg = dict(projects=self.projects, flow="flow", meta="meta", journalctl="journal", ps="ps",
                        flowUnit="flow-fixture.service", querySeconds=2, minimumAgeSeconds=900, maximumAttempts=2,
                        carrierRevision=1)
        self.now = 10_000
        self.state = {"enrolledAt": 8_000, "flows": {}, "rows": {}}
        self.replaced_at = 9_000
        self.retired = True
        self.receipts = True
        self.replaced_by_refresh = True
        self.started = OLD_SESSION
        self.pending = False
        self.active = NEW_SESSION
        self.calls = []
        self.outcomes = ["archived"]
        self.inspections = 0
        self.move_away = False
        self.processes = ""
        self.inspect_other = None
        self.recheck_reply = None
        self.write(OLD_SESSION, ROW)

    def write(self, session, bridge_row, at=None):
        path = self.projects / "fixture" / f"{session}.jsonl"
        path.parent.mkdir(exist_ok=True)
        row = dict(type="bridge-session", sessionId=session, bridgeSessionId=bridge_row,
                   ownerAccountUuid="account", ownerOrganizationUuid="org")
        stamp = {"type": "system", "sessionId": session, "timestamp": datetime.fromtimestamp(at, timezone.utc).isoformat()} if at else None
        path.write_text("".join(json.dumps(item) + "\n" for item in (row, stamp) if item))
        return path.with_suffix("") / "archived.json"

    def append(self, session, **record):
        with (self.projects / "fixture" / f"{session}.jsonl").open("a") as stream:
            stream.write(json.dumps(dict(sessionId=session, **record)) + "\n")

    def response(self, binary, *args, timeout):
        if binary == "ps":
            return self.processes
        request, = args
        if request == "Faculties":
            if self.inspect_other is not None:
                return DIRECTORY.replace(" ] }", " { dcba " + MISSING_ADDRESS + " { Design Missing } [] Opus None } ] }")
            return DIRECTORY
        if request == "Inspect." + MISSING_ADDRESS:
            if isinstance(self.inspect_other, Exception):
                raise self.inspect_other
            return self.inspect_other
        if request == "Inspect." + ADDRESS:
            self.inspections += 1
            if self.inspections > 1 and self.recheck_reply is not None:
                return self.recheck_reply
            old_in_past = "" if self.move_away and self.inspections > 1 else OLD
            return ("Inspected.{ { " + ADDRESS + f" Awake.{NEW} [ {old_in_past} ] [] }} " +
                    f"{{ Some.{{ {NEW} {self.active} Claude Unavailable Unavailable Unbound Active }} None }}" +
                    " [] [] None Released }")
        if request == f"ReadEvents.{OLD}":
            if self.started is None:
                return f"EventsRead.{{ {OLD} [] }}"
            pending = f"PromptSubmitted.{{ Some.{self.started} None fixture }}" if self.pending else ""
            return f"EventsRead.{{ {OLD} [ Started.Some.{self.started} Stopped.{{ Some.{self.started} None [] }} {pending} ] }}"
        raise AssertionError(request)

    def archive(self, cfg, row):
        self.calls.append(row["bridgeSessionId"])
        return self.outcomes.pop(0)

    def moves(self, _):
        return (([("before", OLD, 1_000)] if self.receipts else [])
                + ([(OLD, NEW, self.replaced_at)] if self.replaced_by_refresh else []))

    def run_sweep(self, dry=False, persist=lambda: None):
        self.inspections = 0
        with (patch("sweep.call", self.response), patch("sweep.gone", lambda *_: self.retired),
              patch("sweep.movements", self.moves)):
            return sweep(self.cfg, self.state, persist, lambda: self.now, dry=dry, archive=self.archive)

    def test_requires_recorded_native_start_and_exact_gone(self):
        self.started = None
        self.run_sweep()
        self.assertFalse(self.state["flows"])
        self.started = OLD_SESSION
        self.retired = False
        self.run_sweep()
        self.assertFalse(self.state["flows"])
        self.assertFalse(self.calls)

    def test_start_then_refresh_needs_no_refresh_birth(self):
        self.receipts = False
        self.run_sweep()
        self.now += 901
        self.assertEqual(self.run_sweep(), 0)
        self.assertEqual(self.calls, [ROW])

    def test_takedown_then_start_uses_local_activity_and_gone(self):
        self.receipts = False
        self.replaced_by_refresh = False
        self.write(OLD_SESSION, ROW, at=7_999)
        self.run_sweep()
        self.assertFalse(self.state["flows"])
        self.write(OLD_SESSION, ROW, at=8_999)
        self.run_sweep()
        self.assertFalse(self.calls)
        self.now += 901
        self.assertEqual(self.run_sweep(), 0)
        self.assertEqual(self.calls, [ROW])

    def test_unanswered_flow_event_survives_the_sweep(self):
        marker = self.write(OLD_SESSION, ROW)
        self.run_sweep()
        self.now += 901
        self.pending = True
        self.assertEqual(self.run_sweep(), 0)
        self.assertFalse(marker.exists())
        self.assertFalse(self.calls)

    def test_nonsuccessor_answer_does_not_settle_the_native_prompt(self):
        marker = self.write(OLD_SESSION, ROW)
        self.append(OLD_SESSION, type="user", uuid="word", message={"content": "An unanswered word"})
        self.append(OLD_SESSION, type="assistant", uuid="other", parentUuid="another-branch",
                    message={"content": "A reply on another branch", "stop_reason": "end_turn"})
        self.run_sweep()
        self.now += 901
        self.run_sweep()
        self.assertFalse(marker.exists())
        self.assertFalse(self.calls)
        self.append(OLD_SESSION, type="assistant", uuid="answer", parentUuid="word",
                    message={"content": "A reply to the word", "stop_reason": "end_turn"})
        self.run_sweep()
        self.now += 901
        self.run_sweep()
        self.assertEqual(self.calls, [ROW])

    def test_strict_fifteen_minutes_and_success_is_not_replayed(self):
        self.run_sweep()
        self.assertEqual(self.state["flows"][OLD]["goneBy"], self.now)
        self.now += 900
        self.run_sweep()
        self.assertFalse(self.calls)
        self.now += 1
        self.run_sweep()
        self.run_sweep()
        self.assertEqual(self.calls, [ROW])

    def test_one_retry_and_existing_local_mark(self):
        self.outcomes = ["attachment-unconfirmed", "provider-refused-403"]
        self.run_sweep()
        self.now += 901
        marker = self.write(OLD_SESSION, ROW)
        marker.parent.mkdir()
        before = '{"archived": true, "by":"sdk"}'
        marker.write_text(before)
        self.assertEqual(self.run_sweep(), 1)
        self.assertEqual(self.calls, [ROW])
        self.assertEqual(self.run_sweep(), 1)
        self.run_sweep()
        self.assertEqual(self.calls, [ROW, ROW])
        self.assertEqual(marker.read_text(), before)

    def test_inspect_rejected_logs_the_address_and_does_not_fail(self):
        self.inspect_other = "InspectRejected\n"
        self.state["flows"][OLD] = {"session": OLD_SESSION, "goneBy": self.now - 901}
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            self.assertEqual(self.run_sweep(), 0)
        self.assertIn({"flow": MISSING_ADDRESS, "outcome": "InspectRejected"},
                      [json.loads(line) for line in out.getvalue().splitlines()])
        self.assertEqual(self.calls, [ROW])

    def test_other_inspect_failures_are_not_a_typed_rejection(self):
        for reply in ("", "Inspected.{", "InspectRejected.UnknownAddress", "InspectRejected garbage",
                      "«InspectRejected»", "ReadEventsRejected", OSError("server gone"),
                      subprocess.TimeoutExpired(["meta"], 2), UnicodeDecodeError("utf-8", b"\xff", 0, 1, "bad byte"),
                      subprocess.CalledProcessError(1, ["meta"], output="InspectRejected")):
            with self.subTest(reply=reply), contextlib.redirect_stdout(io.StringIO()):
                self.inspect_other = reply
                self.assertEqual(self.run_sweep(dry=True), 1)
        self.assertFalse(self.calls)

    def test_rejected_recheck_does_not_dispatch(self):
        self.recheck_reply = "InspectRejected"
        self.state["flows"][OLD] = {"session": OLD_SESSION, "goneBy": self.now - 901}
        marker = self.write(OLD_SESSION, ROW)
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            self.assertEqual(self.run_sweep(), 0)
        self.assertIn({"flow": ADDRESS, "outcome": "InspectRejected"},
                      [json.loads(line) for line in out.getvalue().splitlines()])
        self.assertFalse(self.calls)
        self.assertFalse(marker.exists())

    def test_legacy_before_close_gets_one_new_budget_stamped_before_dispatch(self):
        self.state["flows"][OLD] = {"session": OLD_SESSION, "goneBy": self.now - 901}
        legacy = {"attempts": 2, "standing": "failed-before-close"}
        self.state["rows"][ROW] = dict(legacy)
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            self.assertEqual(self.run_sweep(dry=True), 0)
        self.assertIn('"outcome": "would-archive"', out.getvalue())
        self.assertEqual(self.state["rows"][ROW], legacy)
        snapshots = []
        def persist():
            snapshots.append(dict(self.state["rows"][ROW]))
        archive = self.archive
        def dispatch(cfg, row):
            self.assertEqual(self.state["rows"][ROW], snapshots[-1])
            self.assertEqual(snapshots[-1], {"attempts": len(self.calls) + 1, "standing": "unconfirmed",
                                            "carrierRevision": cfg["carrierRevision"]})
            return archive(cfg, row)
        self.archive = dispatch
        self.outcomes = ["trust-unconfirmed", "attachment-unconfirmed"]
        for _ in range(self.cfg["maximumAttempts"]):
            self.assertEqual(self.run_sweep(persist=persist), 1)
        # A later revision must not reset a row already stamped.
        self.cfg["carrierRevision"] += 1
        self.assertEqual(self.run_sweep(persist=persist), 0)
        self.assertEqual(self.calls, [ROW, ROW])
        self.assertEqual(self.state["rows"][ROW], {"attempts": 2, "standing": "failed-before-close",
                                                   "carrierRevision": 1})

    def test_other_legacy_rows_are_not_reset(self):
        self.state["flows"][OLD] = {"session": OLD_SESSION, "goneBy": self.now - 901}
        for standing, attempts in (("archived", 1), ("unconfirmed", 1), ("other", 2)):
            with self.subTest(standing=standing):
                prior = {"attempts": attempts, "standing": standing}
                self.state["rows"][ROW] = dict(prior)
                self.assertEqual(self.run_sweep(), 0)
                self.assertEqual(self.state["rows"][ROW], prior)
        self.assertFalse(self.calls)

    def test_no_current_or_shared_row(self):
        self.run_sweep()
        self.now += 901
        self.move_away = True
        self.run_sweep()
        self.assertFalse(self.calls)
        self.move_away = False
        self.active = OLD_SESSION
        self.run_sweep()
        self.assertFalse(self.calls)
        self.active = NEW_SESSION
        self.write(NEW_SESSION, ROW)
        self.run_sweep()
        self.assertFalse(self.calls)

    def test_no_archive_in_read_only_run(self):
        self.run_sweep(dry=True)
        self.now += 901
        self.run_sweep(dry=True)
        self.assertFalse(self.calls)
        self.assertFalse((self.projects / "fixture" / OLD_SESSION / "archived.json").exists())

    def test_no_write_on_gone_lost_after_start_check(self):
        self.run_sweep()
        self.now += 901
        with (patch("sweep.call", self.response), patch("sweep.gone", side_effect=[True, False]),
              patch("sweep.movements", self.moves)):
            sweep(self.cfg, self.state, lambda: None, lambda: self.now, archive=self.archive)
        self.assertFalse(self.state["flows"])
        self.assertFalse(self.calls)

    def test_activation_enrols_once_and_keeps_historical_replacements_out(self):
        path = self.projects / "state" / "sweep.json"
        enrol(path, lambda: 8_000)
        enrol(path, lambda: 15_000)
        self.state = json.loads(path.read_text())
        self.assertEqual(self.state["enrolledAt"], 8_000)
        self.replaced_at = 7_999
        self.run_sweep()
        self.assertFalse(self.state["flows"])
        self.assertFalse(self.calls)

    def test_archived_row_is_not_retaken_if_native_identity_changes(self):
        self.run_sweep()
        self.now += 901
        self.run_sweep()
        self.started = "cccccccc-0000-0000-0000-000000000000"
        self.write(self.started, ROW)
        self.run_sweep()
        self.now += 901
        self.run_sweep()
        self.assertEqual(self.calls, [ROW])

    def test_unconfirmed_close_cannot_be_replayed(self):
        self.outcomes = ["archive-unconfirmed"]
        self.run_sweep()
        self.now += 901
        self.assertEqual(self.run_sweep(), 1)
        self.run_sweep()
        self.assertEqual(self.calls, [ROW])
        self.assertEqual(self.state["rows"][ROW]["standing"], "unconfirmed")

    def test_exact_local_process_still_running(self):
        self.run_sweep()
        self.now += 901
        self.processes = "claude --remote-control --resume=" + OLD_SESSION
        self.run_sweep()
        self.assertFalse(self.calls)

    def test_other_running_native_session_with_same_row_is_left(self):
        self.run_sweep()
        self.now += 901
        other = "cccccccc-0000-0000-0000-000000000000"
        self.write(other, ROW)
        self.processes = "claude --remote-control --resume=" + other
        self.run_sweep()
        self.assertFalse(self.calls)

    def test_local_mark_failure_is_reported_and_account_not_touched(self):
        self.run_sweep()
        self.now += 901
        with patch("sweep.archive_local", side_effect=PermissionError):
            self.assertEqual(self.run_sweep(), 1)
        self.assertFalse(self.calls)


@unittest.skipUnless(shutil.which("tmux") and shutil.which("env"), "needs a private tmux server")
class CarrierTest(unittest.TestCase):
    def trial(self, shown, return_code, trust=False):
        with tempfile.TemporaryDirectory() as name:
            root = Path(name)
            projects = root / "projects"
            projects.mkdir()
            cwd = root / "trusted"
            cwd.mkdir()
            profile = projects / re.sub(r"[^A-Za-z0-9]", "-", str(cwd))
            profile.mkdir()
            unrelated = profile / "other-session.jsonl"
            unrelated.write_text("keep me")
            sentinel = root / "exit-entered"
            fake = root / "claude"
            banner = "Trust this folder?" if trust else "remote-control is active\nhttps://claude.ai/code/session_" + shown
            fake.write_text(
                f"#!{sys.executable}\n"
                "import sys\n"
                "from pathlib import Path\n"
                f"assert Path.cwd() == Path({str(cwd)!r})\n"
                f"print({banner!r}, flush=True)\n"
                "if input().strip() == '/exit':\n"
                f"    Path({str(sentinel)!r}).touch()\n"
                "    log = Path(sys.argv[sys.argv.index('--debug-file') + 1])\n"
                f"    log.write_text('Torn down (archive={return_code})')\n"
            )
            fake.chmod(0o700)
            standing = carrier({
                "projects": str(projects), "scratch": name, "carrierDirectory": str(cwd), "model": "played",
                "transcriptVersion": "2.1.358", "claude": str(fake),
                "tmux": shutil.which("tmux"), "env": shutil.which("env"),
                "columns": 150, "lines": 40,
                "querySeconds": 3, "carrierSeconds": 3, "pollSeconds": 0.12,
            }, {"type": "bridge-session", "bridgeSessionId": ROW, "ownerAccountUuid": "played"})
            self.assertEqual(list(profile.iterdir()), [unrelated])
            self.assertEqual(unrelated.read_text(), "keep me")
            return standing, sentinel.exists()

    def test_archives_only_the_exact_active_row(self):
        self.assertEqual(self.trial("fake0", 200), ("archived", True))
        self.assertEqual(self.trial("other", 200), ("wrong-row", False))

    def test_submitted_close_without_200_is_unconfirmed(self):
        self.assertEqual(self.trial("fake0", 500), ("archive-unconfirmed", True))

    def test_trust_prompt_is_not_accepted(self):
        self.assertEqual(self.trial("fake0", 200, trust=True), ("trust-unconfirmed", False))


if __name__ == "__main__":
    unittest.main()
