"""Exercise the packaged poll with local Claude, Codex and Flow fixtures."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import threading
from http.server import BaseHTTPRequestHandler, HTTPServer

heartbeat, codex, flow = sys.argv[1:]


class Usage(BaseHTTPRequestHandler):
    requests = 0

    def do_GET(self):
        type(self).requests += 1
        if self.headers.get("Authorization") != "Bearer fixture-token":
            self.send_error(401)
            return
        body = json.dumps({
            "seven_day": {"utilization": 13, "resets_at": "fixture-date"},
        }).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        self.wfile.write(body)


with tempfile.TemporaryDirectory() as scratch, HTTPServer(("127.0.0.1", 0), Usage) as server:
    root = Path(scratch)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    try:
        credentials = root / "credentials.json"
        credentials.write_text('{"claudeAiOauth":{"accessToken":"fixture-token"}}')
        state = root / "state"
        notice = root / "notice"
        attempts = root / "attempts"
        codex_calls = root / "codex-calls"
        reports = root / "usage"
        config = root / "usage-heartbeat.conf"
        required_settings = {
            "BeatMinutes": "0180",
            "StatePath": str(state),
            "ReportDirectory": str(reports),
            "NoticeAddress": "{ Direction System }",
            "ClaudeCredentialsPath": str(credentials),
            "ClaudeUsageUrl": f"http://127.0.0.1:{server.server_port}/fixture",
            "ClaudeBetaHeader": "fixture: enabled",
            "ClaudeWindows": "seven_day",
            "ClaudeScopedLimits": "fixture",
            "ClaudeTimeoutSeconds": "5",
            "CodexTimeoutSeconds": "5",
        }
        retired_settings = [
            "ToolPath=/not-used",
            "FlowCommand=/not-used",
            "CodexUsageCommand=/not-used",
            "TickCalendar=not-used",
            "TimerUnit=not-used",
        ]

        def write_config(settings, *extra):
            lines = ["; One Key=Value per line", "", "  "]
            lines.extend(f"{key}={value}" for key, value in settings.items())
            config.write_text("\n".join([*lines, *retired_settings, *extra]) + "\n")

        # The fixture is available only via the explicit Codex path.
        env = dict(
            os.environ, HOME=scratch, PATH=scratch, HEARTBEAT_NOTICE=str(notice),
            HEARTBEAT_NOTICE_ATTEMPTS=str(attempts), HEARTBEAT_CODEX_CALLS=str(codex_calls),
            NO_PROXY="127.0.0.1", no_proxy="127.0.0.1",
        )
        command = [heartbeat, "--config", str(config), "--flow", flow, "--codex", codex]

        def rejects(settings, message, *extra):
            write_config(settings, *extra)
            result = subprocess.run(command, env=env, capture_output=True, text=True, timeout=20)
            assert result.returncode == 2 and message in result.stderr, result
            assert not any(path.exists() for path in (state, notice, reports, attempts, codex_calls))
            assert Usage.requests == 0

        for key in required_settings:
            missing = {field: value for field, value in required_settings.items() if field != key}
            rejects(missing, f"missing configuration key: {key}")
            rejects(required_settings | {key: ""}, f"empty configuration value: {key}")
        for key in ("BeatMinutes", "ClaudeTimeoutSeconds", "CodexTimeoutSeconds"):
            rejects(required_settings | {key: "2.5"}, f"{key} must be a non-negative integer")

        rejects(required_settings, "duplicate configuration key: BeatMinutes", "BeatMinutes=1")
        for malformed in (" BeatMinutes=1", "BareKey", "# not a semicolon comment", "Bad Key=value"):
            rejects(required_settings, "malformed configuration line", malformed)

        write_config(required_settings)
        dry = subprocess.check_output([*command, "--dry-run"], env=env, text=True, timeout=20)
        assert "| Claude seven_day | 13% | fixture-date |" in dry, dry
        assert "| OpenAI week (Codex fixture) | 27% |" in dry, dry
        assert not any(path.exists() for path in (state, notice, reports, attempts))

        previous = "LastBeat=0\nFixtureNote=untouched\n"
        state.write_text(previous)
        failed = subprocess.run(
            command, env=dict(env, HEARTBEAT_NOTICE_OUTCOME="fail"),
            capture_output=True, text=True, timeout=20,
        )
        assert failed.returncode == 7 and "Flow client exited 7" in failed.stderr, failed
        [report] = reports.glob("usage-*.md")
        report_text = report.read_text()
        report_mtime = report.stat().st_mtime_ns
        pending = state.read_text()
        assert set(pending.splitlines()) == {"LastBeat=0", "FixtureNote=untouched", f"PendingReport={report}"}
        sent_notice = f"Send.{{ {{ Direction System }} Notice.{report} }}"

        dry = subprocess.check_output([*command, "--dry-run"], env=env, text=True, timeout=20)
        assert dry == f"{report}\n{report_text}"
        assert attempts.read_text().splitlines() == [sent_notice]
        assert state.read_text() == pending and not notice.exists()

        refused = subprocess.run(
            command, env=dict(env, HEARTBEAT_NOTICE_OUTCOME="refuse"),
            capture_output=True, text=True, timeout=20,
        )
        assert refused.returncode == 1 and "Flow did not accept Notice" in refused.stderr, refused
        assert state.read_text() == pending and not notice.exists()
        subprocess.run(command, env=env, check=True, timeout=20)
        assert notice.read_text().splitlines() == [sent_notice]
        assert report_text == report.read_text() and report_mtime == report.stat().st_mtime_ns
        assert list(reports.glob("usage-*.md")) == [report]
        assert attempts.read_text().splitlines() == [sent_notice] * 3
        assert Usage.requests == 2 and codex_calls.read_text().splitlines() == ["read"] * 2
        saved = state.read_text()
        assert "FixtureNote=untouched" in saved and "PendingReport=" not in saved
        assert any(line.startswith("LastBeat=") and int(line[9:]) > 0 for line in saved.splitlines())

        notice.unlink()
        subprocess.run(command, env=env, check=True, timeout=20)
        assert state.read_text() == saved and not notice.exists()
        assert attempts.read_text().splitlines() == [sent_notice] * 3
        assert Usage.requests == 2 and codex_calls.read_text().splitlines() == ["read"] * 2
    finally:
        server.shutdown()
        thread.join()
