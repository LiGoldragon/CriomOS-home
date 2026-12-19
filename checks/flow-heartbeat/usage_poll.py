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
        (root / "codex").symlink_to(codex)
        credentials = root / "credentials.json"
        credentials.write_text('{"claudeAiOauth":{"accessToken":"fixture-token"}}')
        state = root / "state"
        notice = root / "notice"
        reports = root / "usage"
        config = root / "usage-heartbeat.conf"
        config.write_text(f"""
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
ToolPath=/not-used
FlowCommand=/not-used
CodexUsageCommand=/not-used
TickCalendar=not-used
TimerUnit=not-used
""")
        # PATH supplies only the Home-selected Codex executable. All other
        # programs must come from the actual packaged heartbeat.
        env = dict(os.environ, HOME=scratch, PATH=scratch, HEARTBEAT_NOTICE=str(notice),
                   NO_PROXY="127.0.0.1", no_proxy="127.0.0.1")
        command = [heartbeat, "--config", str(config), "--flow", flow]
        dry = subprocess.check_output([*command, "--dry-run"], env=env, text=True, timeout=20)
        assert "| Claude seven_day | 13% | fixture-date |" in dry, dry
        assert "| OpenAI week (Codex fixture) | 27% |" in dry, dry
        assert not state.exists() and not notice.exists() and not reports.exists()
        subprocess.run(command, env=env, check=True, timeout=20)
        [report] = reports.glob("usage-*.md")
        assert "| Claude seven_day | 13% |" in report.read_text()
        assert "| OpenAI week (Codex fixture) | 27% |" in report.read_text()
        assert notice.read_text() == f"Send.{{ {{ Direction System }} Notice.{report} }}\n"
        assert Usage.requests == 2
        saved = state.read_text()
        assert saved.startswith("LastBeat=")
        notice.unlink()
        subprocess.run(command, env=env, check=True, timeout=20)
        assert state.read_text() == saved and not notice.exists() and Usage.requests == 2
    finally:
        server.shutdown()
        thread.join()
