import json
import shutil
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
DIRECTORY = "FacultyDirectory.{ [ { abcd " + ADDRESS + " { Design Instance } [] Opus None } ] }"
ROW = "cse_fake0"


class SweepTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.projects = Path(tmp.name)
        self.cfg = dict(projects=self.projects, flow="flow", meta="meta", journalctl="journal", ps="ps",
                        flowUnit="flow-fixture.service", querySeconds=2, minimumAgeSeconds=900, maximumAttempts=2)
        self.now = 10_000
        self.state = {"enrolledAt": 8_000, "flows": {}, "rows": {}}
        self.replaced_at = 9_000
        self.retired = True
        self.receipts = True
        self.started = OLD_SESSION
        self.active = NEW_SESSION
        self.calls = []
        self.outcomes = ["archived"]
        self.inspections = 0
        self.move_away = False
        self.processes = ""
        self.write(OLD_SESSION, ROW)

    def write(self, session, bridge_row):
        path = self.projects / "fixture" / f"{session}.jsonl"
        path.parent.mkdir(exist_ok=True)
        row = dict(type="bridge-session", sessionId=session, bridgeSessionId=bridge_row,
                   ownerAccountUuid="account", ownerOrganizationUuid="org")
        path.write_text(json.dumps(row) + "\n")
        return path.with_suffix("") / "archived.json"

    def response(self, binary, *args, timeout):
        if binary == "ps":
            return self.processes
        request, = args
        if request == "Faculties":
            return DIRECTORY
        if request == "Inspect." + ADDRESS:
            self.inspections += 1
            old_in_past = "" if self.move_away and self.inspections > 1 else OLD
            return ("Inspected.{ { " + ADDRESS + f" Awake.{NEW} [ {old_in_past} ] [] }} " +
                    f"{{ Some.{{ {NEW} {self.active} Claude Unavailable Unavailable Unbound Active }} None }}" +
                    " [] [] None Released }")
        if request == f"ReadEvents.{OLD}":
            return f"EventsRead.{{ {OLD} [ Started.Some.{self.started} Stopped.{{ Some.{self.started} None [] }} ] }}"
        raise AssertionError(request)

    def archive(self, cfg, row):
        self.calls.append(row["bridgeSessionId"])
        return self.outcomes.pop(0)

    def moves(self, _):
        return ([("before", OLD, 1_000)] if self.receipts else []) + [(OLD, NEW, self.replaced_at)]

    def run_sweep(self, dry=False):
        self.inspections = 0
        with (patch("sweep.call", self.response), patch("sweep.gone", lambda *_: self.retired),
              patch("sweep.movements", self.moves)):
            sweep(self.cfg, self.state, lambda: None, lambda: self.now, dry=dry, archive=self.archive)

    def test_requires_birth_and_exact_gone(self):
        self.receipts = False  # spare/adopted or no Flow launch receipt
        self.run_sweep()
        self.assertFalse(self.state["flows"])
        self.receipts = True
        self.retired = False
        self.run_sweep()
        self.assertFalse(self.state["flows"])
        self.assertFalse(self.calls)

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
        self.run_sweep()
        self.assertEqual(self.calls, [ROW])
        self.run_sweep()
        self.run_sweep()
        self.assertEqual(self.calls, [ROW, ROW])
        self.assertEqual(marker.read_text(), before)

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
        self.run_sweep()
        self.run_sweep()
        self.assertEqual(self.calls, [ROW])
        self.assertEqual(self.state["rows"][ROW]["standing"], "unconfirmed")

    def test_exact_local_process_still_running(self):
        self.run_sweep()
        self.now += 901
        self.processes = "claude --remote-control --resume=" + OLD_SESSION
        self.run_sweep()
        self.assertFalse(self.calls)


@unittest.skipUnless(shutil.which("tmux") and shutil.which("env"), "needs a private tmux server")
class CarrierTest(unittest.TestCase):
    def trial(self, shown, return_code):
        with tempfile.TemporaryDirectory() as name:
            root = Path(name)
            projects = root / "projects"
            projects.mkdir()
            sentinel = root / "exit-entered"
            fake = root / "claude"
            fake.write_text(
                f"#!{sys.executable}\n"
                "import sys\n"
                "from pathlib import Path\n"
                f"print('remote-control is active\\nhttps://claude.ai/code/session_{shown}', flush=True)\n"
                "if input().strip() == '/exit':\n"
                f"    Path({str(sentinel)!r}).touch()\n"
                "    log = Path(sys.argv[sys.argv.index('--debug-file') + 1])\n"
                f"    log.write_text('Torn down (archive={return_code})')\n"
            )
            fake.chmod(0o700)
            standing = carrier({
                "projects": str(projects), "scratch": name, "model": "played",
                "transcriptVersion": "2.1.358", "claude": str(fake),
                "tmux": shutil.which("tmux"), "env": shutil.which("env"),
                "columns": 150, "lines": 40,
                "querySeconds": 3, "carrierSeconds": 3, "pollSeconds": 0.12,
            }, {"type": "bridge-session", "bridgeSessionId": ROW, "ownerAccountUuid": "played"})
            self.assertFalse(list(projects.iterdir()))
            return standing, sentinel.exists()

    def test_archives_only_the_exact_active_row(self):
        self.assertEqual(self.trial("fake0", 200), ("archived", True))
        self.assertEqual(self.trial("other", 200), ("wrong-row", False))

    def test_submitted_close_without_200_is_unconfirmed(self):
        self.assertEqual(self.trial("fake0", 500), ("archive-unconfirmed", True))


if __name__ == "__main__":
    unittest.main()
