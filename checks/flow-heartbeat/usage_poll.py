"""Exercise the packaged poll with local Claude, Codex and Flow fixtures."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, HTTPServer

heartbeat, codex, flow, hung_codex_heartbeat = sys.argv[1:5]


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
            "FlowTimeoutSeconds": "1",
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
        def poll_command(start_timeout="12", executable=heartbeat):
            return [
                executable, "--config", str(config), "--flow", flow,
                "--start-timeout-seconds", start_timeout, "--codex", codex,
            ]

        command = poll_command()

        def rejects(settings, message, *extra, case=None, start_timeout="12"):
            write_config(settings, *extra)
            result = subprocess.run(
                poll_command(start_timeout), env=env, capture_output=True, text=True, timeout=20,
            )
            assert result.returncode == 2 and message in result.stderr, (case, result)
            assert not any(path.exists() for path in (state, notice, reports, attempts, codex_calls))
            assert Usage.requests == 0

        for key in required_settings:
            missing = {field: value for field, value in required_settings.items() if field != key}
            rejects(missing, f"missing configuration key: {key}")
            rejects(required_settings | {key: ""}, f"empty configuration value: {key}")
        for key in ("BeatMinutes", "ClaudeTimeoutSeconds", "CodexTimeoutSeconds", "FlowTimeoutSeconds"):
            for value in ("0", "-3", " 10", "10 ", "2.5"):
                rejects(
                    required_settings | {key: value}, f"{key} must be a positive integer",
                    case=f"{key}={value!r}",
                )
        for key, overflow in (
            ("BeatMinutes", "153722867280912931"),
            ("ClaudeTimeoutSeconds", "9223372036855"),
            ("CodexTimeoutSeconds", "18446744073709551616"),
            ("FlowTimeoutSeconds", "9223372036855"),
        ):
            rejects(required_settings | {key: overflow}, f"{key} overflows its duration")

        rejects(required_settings, "StartTimeoutSeconds must be a positive integer", start_timeout="0")
        rejects(required_settings, "StartTimeoutSeconds overflows its duration", start_timeout="9223372036855")
        rejects(
            required_settings,
            "per-call deadlines total 11s; must be less than StartTimeoutSeconds=11s",
            start_timeout="11",
        )
        for key, value in (
            ("ClaudeTimeoutSeconds", "6"),
            ("CodexTimeoutSeconds", "6"),
            ("FlowTimeoutSeconds", "2"),
        ):
            rejects(
                required_settings | {key: value},
                "per-call deadlines total 12s; must be less than StartTimeoutSeconds=11s",
                start_timeout="11",
            )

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

        state.write_text(pending)
        started = time.monotonic()
        hung = subprocess.run(
            command, env=dict(env, HEARTBEAT_NOTICE_OUTCOME="hang"),
            capture_output=True, text=True, timeout=20,
        )
        elapsed = time.monotonic() - started
        assert hung.returncode == 137 and "Flow client exited 137" in hung.stderr, hung
        # Flow has 1s; the next distinct deadline (Claude or Codex) is 5s.
        assert elapsed < 3, f"Flow hang outlived its own deadline: {elapsed:.2f}s"
        print(f"Flow hang ended after {elapsed:.2f}s")
        assert state.read_text() == pending and not notice.exists()
        assert Usage.requests == 2 and codex_calls.read_text().splitlines() == ["read"] * 2
        assert attempts.read_text().splitlines() == [sent_notice] * 4

        gone = root / "vanished-report.md"
        pending_line = f"PendingReport={gone}\n"
        state.write_text(saved + pending_line)
        early_dry = subprocess.run(
            [*command, "--dry-run"], env=env, capture_output=True, text=True, timeout=20, check=True,
        )
        assert "pending report is missing" in early_dry.stderr and not early_dry.stdout, early_dry
        assert state.read_text() == saved + pending_line
        early = subprocess.run(
            command, env=env, capture_output=True, text=True, timeout=20, check=True,
        )
        assert "pending report is missing" in early.stderr and state.read_text() == saved, early
        assert not notice.exists() and Usage.requests == 2

        state.write_text(previous + pending_line)
        due_dry = subprocess.run(
            [*command, "--dry-run"], env=env, capture_output=True, text=True, timeout=20, check=True,
        )
        assert "pending report is missing" in due_dry.stderr and "| Claude seven_day |" in due_dry.stdout
        assert state.read_text() == previous + pending_line and not notice.exists()
        assert Usage.requests == 3 and codex_calls.read_text().splitlines() == ["read"] * 3
        due = subprocess.run(
            command, env=env, capture_output=True, text=True, timeout=20, check=True,
        )
        assert "pending report is missing" in due.stderr
        assert Usage.requests == 4 and codex_calls.read_text().splitlines() == ["read"] * 4
        assert str(gone) not in attempts.read_text()
        assert attempts.read_text().splitlines()[4:] == notice.read_text().splitlines()
        assert "FixtureNote=untouched" in state.read_text() and "PendingReport=" not in state.read_text()

        write_config(required_settings | {"CodexTimeoutSeconds": "1"})
        started = time.monotonic()
        hung_codex = subprocess.run(
            [*poll_command(executable=hung_codex_heartbeat), "--now", "--dry-run"],
            env=env, capture_output=True, text=True, timeout=20, check=True,
        )
        elapsed = time.monotonic() - started
        assert codex_calls.read_text().splitlines() == ["read"] * 4 + ["hang"]
        assert "| OpenAI | reading failed | |" in hung_codex.stdout, hung_codex
        assert elapsed < 3, f"TERM-ignoring Codex usage outlived its deadline: {elapsed:.2f}s"
        print(f"Codex hang ended after {elapsed:.2f}s")
    finally:
        server.shutdown()
        thread.join()

if sys.argv[5:] == ["--prove-mutants"]:
    source = Path(heartbeat).read_text()
    strict = "^[0-9]+$"
    flow_deadline = 'timeout --signal=KILL "$flow_timeout"'
    with tempfile.TemporaryDirectory() as scratch:
        for name, original, replacement, expected_failure in (
            ("MG", strict, "^-?[0-9]+$", "BeatMinutes='-3'"),
            ("MK", strict, "^[[:space:]]*[0-9]+[[:space:]]*$", "BeatMinutes=' 10'"),
            ("MFS", flow_deadline, 'timeout --signal=KILL "$start_timeout"', "Flow hang outlived"),
            ("MFC", flow_deadline, 'timeout --signal=KILL "$claude_timeout"', "Flow hang outlived"),
        ):
            assert source.count(original) == 1, name
            mutant = Path(scratch) / name
            mutant.write_text(source.replace(original, replacement))
            mutant.chmod(0o700)
            result = subprocess.run(
                [sys.executable, "-B", __file__, str(mutant), codex, flow, hung_codex_heartbeat],
                capture_output=True, text=True, timeout=45,
            )
            assert result.returncode == 1 and expected_failure in result.stderr, (name, result)
            print(f"{name} caught at {expected_failure}")
