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
        reports = root / "usage"
        config = root / "usage-heartbeat.conf"
        required_settings = f"""
BeatMinutes=180
StatePath={state}
ReportDirectory={reports}
NoticeAddress={{ Direction System }}
ClaudeCredentialsPath={credentials}
ClaudeUsageUrl=http://127.0.0.1:{server.server_port}/fixture
ClaudeBetaHeader=fixture: enabled
ClaudeWindows=seven_day
ClaudeScopedLimits=fixture
ClaudeTimeoutSeconds=5
CodexTimeoutSeconds=5
""".strip().splitlines()
        retired_settings = """
ToolPath=/not-used
FlowCommand=/not-used
CodexUsageCommand=/not-used
TickCalendar=not-used
TimerUnit=not-used
""".strip().splitlines()

        def write_config(lines):
            config.write_text("\n".join([*lines, *retired_settings]) + "\n")

        # The fixture is available only via the explicit Codex path.
        env = dict(os.environ, HOME=scratch, PATH=scratch, HEARTBEAT_NOTICE=str(notice),
                   NO_PROXY="127.0.0.1", no_proxy="127.0.0.1")
        command = [heartbeat, "--config", str(config), "--flow", flow, "--codex", codex]
        for line in required_settings:
            write_config([setting for setting in required_settings if setting != line])
            result = subprocess.run(command, env=env, capture_output=True, text=True, timeout=20)
            key = line.split("=", 1)[0]
            assert result.returncode == 2 and f"missing configuration key: {key}" in result.stderr
        write_config([*required_settings, "BeatMinutes=1"])
        result = subprocess.run(command, env=env, capture_output=True, text=True, timeout=20)
        assert result.returncode == 2 and "duplicate configuration key: BeatMinutes" in result.stderr
        assert not any(path.exists() for path in (state, notice, reports))
        assert Usage.requests == 0

        write_config(required_settings)
        dry = subprocess.check_output([*command, "--dry-run"], env=env, text=True, timeout=20)
        assert "| Claude seven_day | 13% | fixture-date |" in dry, dry
        assert "| OpenAI week (Codex fixture) | 27% |" in dry, dry
        assert not state.exists() and not notice.exists() and not reports.exists()

        previous = "LastBeat=0\nFixtureNote=untouched\n"
        state.write_text(previous)
        for outcome in ("fail", "refuse"):
            rejected = subprocess.run(
                command, env=dict(env, HEARTBEAT_NOTICE_OUTCOME=outcome),
                capture_output=True, text=True, timeout=20,
            )
            assert rejected.returncode == 1
            assert state.read_text() == previous and not notice.exists()
            if outcome == "refuse":
                assert "Flow did not accept Notice" in rejected.stderr

        subprocess.run(command, env=env, check=True, timeout=20)
        assert any(
            "| Claude seven_day | 13% | fixture-date |" in report.read_text()
            and "| OpenAI week (Codex fixture) | 27% |" in report.read_text()
            and notice.read_text() == f"Send.{{ {{ Direction System }} Notice.{report} }}\n"
            for report in reports.glob("usage-*.md")
        )
        assert Usage.requests == 4
        saved = state.read_text()
        assert "FixtureNote=untouched" in saved and saved != previous
        notice.unlink()
        subprocess.run(command, env=env, check=True, timeout=20)
        assert state.read_text() == saved and not notice.exists() and Usage.requests == 4
    finally:
        server.shutdown()
        thread.join()
