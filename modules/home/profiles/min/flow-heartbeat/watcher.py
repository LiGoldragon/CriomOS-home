#!/usr/bin/env python3
"""Outside watcher of the Flow Nexus. Stdlib only; run with `python3 -I`.

Every interval, address, title, command path, message and prompt is in the
config file; only the config path is here (overridable with --config).
"""
import argparse
import json
import os
import re
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

DEFAULT_CONFIG = "/home/li/.config/flow-outside-watcher/config.json"


# ---------------------------------------------------------------- utilities

def load_config(path):
    with open(path) as f:
        return json.load(f)


def fill(template, values):
    """Replace {name} for known names only; other braces stay as written."""
    return re.sub(r"\{([A-Za-z_]+)\}",
                  lambda m: str(values[m.group(1)]) if m.group(1) in values else m.group(0),
                  template)


def now():
    return datetime.now(timezone.utc).astimezone()


def clean_env(cfg):
    """os.environ without Flow/Herdr/Claude-session/Codex binding variables."""
    o = cfg["outside"]
    prefixes = tuple(o["removeEnvPrefixes"])
    keep = set(o["keepEnv"])
    env = {k: v for k, v in os.environ.items() if k in keep or not k.startswith(prefixes)}
    removed = sorted(k for k in os.environ if k not in env)
    return env, removed


def helper_env(cfg, env):
    e = dict(env)
    e.update(cfg["helper"]["env"])
    return e


def path_env(cfg, env):
    e = dict(env)
    pre = cfg["outside"]["pathPrepend"]
    e["PATH"] = ":".join(pre + [p for p in e.get("PATH", "").split(":") if p and p not in pre])
    return e


def run(argv, env, timeout, input_text=None, cwd=None):
    try:
        p = subprocess.run(argv, env=env, capture_output=True, text=True,
                           timeout=timeout, input=input_text, cwd=cwd)
        return p.returncode, p.stdout, p.stderr
    except subprocess.TimeoutExpired:
        return 124, "", "timeout"
    except OSError as e:
        return 127, "", str(e)


# ------------------------------------------------------------------- checks

def flow_cmd(cfg, env, arg, timeout=None):
    return run([cfg["commands"]["flow"], arg], env,
               timeout or cfg["flow"]["timeoutSeconds"])


def check_flow(cfg, env):
    code, out, err = flow_cmd(cfg, env, cfg["flow"]["probe"])
    ok = code == 0 and out.strip().startswith(cfg["flow"]["okPrefix"])
    return ok, (out.strip() or err.strip() or f"exit {code}")[:200]


def find_pane(cfg, env, title):
    code, out, err = run([cfg["helper"]["path"], "agent", "list"],
                         helper_env(cfg, env), cfg["commands"]["commandTimeoutSeconds"])
    if code != 0:
        return None, f"agent list failed ({code}): {err.strip()[:100]}"
    try:
        agents = json.loads(out)["result"]["agents"]
    except (ValueError, KeyError):
        return None, "agent list not JSON"
    for a in agents:
        if title in (a.get("display_agent") or "") or title in (a.get("terminal_title") or ""):
            return a["pane_id"], ""
    return None, f"no pane titled {title!r}"


# -------------------------------------------------------------------- state

def load_state(cfg):
    try:
        previous = json.loads(Path(cfg["paths"]["state"]).read_text())
        return {"flow": previous.get("flow")}
    except (OSError, ValueError):
        return {"flow": None}


def save_state(cfg, state):
    p = Path(cfg["paths"]["state"])
    p.parent.mkdir(parents=True, exist_ok=True)
    tmp = p.with_suffix(".tmp")
    tmp.write_text(json.dumps(state, indent=1))
    tmp.replace(p)


# ------------------------------------------------------------------ outside

def outside_argv(cfg, test):
    o = cfg["outside"]
    tools = o["testAllowedTools"] if test else o["allowedTools"]
    turns = o["testMaxTurns"] if test else o["maxTurns"]
    return ([cfg["commands"]["claude"], "-p", "--model", o["model"], "--strict-mcp-config",
             "--no-session-persistence", "--output-format", "text",
             "--max-turns", str(turns), "--allowedTools"] + tools)


def outside_prompt(cfg, test, failure):
    o = cfg["outside"]
    values = {"failure": failure,
              "helper": Path(cfg["helper"]["path"]).name,
              "helper_path": cfg["helper"]["path"],
              "direction_title": cfg["panes"]["directionTitle"]}
    return fill(o["testPrompt"] if test else o["prompt"], values)


def start_outside(cfg, test, failure, dry):
    env, removed = clean_env(cfg)
    env = path_env(cfg, helper_env(cfg, env))
    argv = outside_argv(cfg, test)
    prompt = outside_prompt(cfg, test, failure)
    cwd = cfg["paths"]["outsideCwd"]
    leftover = [k for k in env if k.startswith(("FLOW_", "HERDR_"))]
    if dry:
        print("  WOULD start outside thread")
        print("    argv:", argv)
        print("    cwd:", cwd, " timeout:", cfg["outside"]["timeoutSeconds"], "s")
        print("    env removed:", removed)
        print("    env added/changed: PATH=" + env["PATH"], cfg["helper"]["env"])
        print("    prompt (stdin):", prompt.replace("\n", "\n      "))
        return None
    Path(cwd).mkdir(parents=True, exist_ok=True)
    pat = cfg["paths"]["testOutsideLogPattern" if test else "outsideLogPattern"]
    log = Path(cfg["paths"]["outsideLogDir"]) / fill(pat, {"timestamp": now().strftime("%Y%m%dT%H%M%S")})
    log.parent.mkdir(parents=True, exist_ok=True)
    code, out, err = run(argv, env, cfg["outside"]["timeoutSeconds"], input_text=prompt, cwd=cwd)
    log.write_text(f"exit {code}\nFLOW_/HERDR_ vars in env: {leftover}\n--- stdout\n{out}\n--- stderr\n{err}\n")
    return {"exit": code, "stdout": out, "stderr": err, "log": str(log),
            "removed": removed, "leftover": leftover}


# ---------------------------------------------------------------------- run

def append_run_log(cfg, record):
    p = Path(cfg["paths"]["runLog"])
    p.parent.mkdir(parents=True, exist_ok=True)
    with p.open("a") as f:
        f.write(json.dumps(record) + "\n")


def cmd_run(cfg, dry):
    env, _ = clean_env(cfg)
    state = load_state(cfg)
    actions = []
    new_failure = None
    t = now()

    flow_ok, flow_detail = check_flow(cfg, env)
    print(f"flow: {'ok' if flow_ok else 'FAILED'} ({flow_detail})")
    if flow_ok:
        state["flow"] = None  # outage over
    else:
        rec = state["flow"]
        if rec is None:
            rec = state["flow"] = {"start": t.isoformat(), "prompted": False}
            new_failure = f"Flow did not answer the probe ({flow_detail})"
        if not rec["prompted"]:
            pane, why = find_pane(cfg, env, cfg["panes"]["directionTitle"])
            text = cfg["messages"]["directionPrompt"]
            if pane is None:
                actions.append(f"direction-prompt-skipped({why})")
                print("  cannot prompt direction:", why)
            else:
                print(f"  {'WOULD prompt' if dry else 'prompting'} direction pane {pane}: {text}")
                if not dry:
                    code, _, err = run([cfg["helper"]["path"], "agent", "prompt", pane, text],
                                       helper_env(cfg, env), cfg["commands"]["commandTimeoutSeconds"])
                    rec["prompted"] = code == 0
                    actions.append(f"direction-prompt:{pane}:exit{code}")
                else:
                    actions.append(f"WOULD direction-prompt:{pane}")
        else:
            print("  already prompted for this outage")

    if new_failure:
        r = start_outside(cfg, False, new_failure, dry)
        if dry:
            actions.append("WOULD outside-thread")
        else:
            actions.append(f"outside-thread:exit{r['exit']}:{r['log']}")

    if not dry:
        save_state(cfg, state)
    append_run_log(cfg, {"time": t.isoformat(), "dryRun": dry, "flow": "ok" if flow_ok else "failed",
                         "actions": actions})
    return 0


def cmd_test_outside(cfg):
    r = start_outside(cfg, True, "test only", False)
    print("exit code:", r["exit"])
    print("env vars removed:", len(r["removed"]), r["removed"])
    print("FLOW_/HERDR_ vars left in outside env:", r["leftover"] or "none")
    print("log:", r["log"])
    print("--- output")
    print(r["stdout"].strip())
    if r["stderr"].strip():
        print("--- stderr")
        print(r["stderr"].strip())
    return 0 if r["exit"] == 0 and not r["leftover"] else 1


# ------------------------------------------------------------------ install

def cmd_install(cfg, enable):
    s = cfg["systemd"]
    unit_dir = Path(s["unitDir"])
    unit_dir.mkdir(parents=True, exist_ok=True)
    service = (f"[Unit]\nDescription={s['description']}\n\n"
               f"[Service]\nType=oneshot\n"
               f"ExecStart={s['python']} -I {s['script']} run\n")
    timer = (f"[Unit]\nDescription={s['description']} timer\n\n"
             f"[Timer]\nOnCalendar={s['onCalendar']}\nAccuracySec={s['accuracySec']}\n"
             f"Persistent={'true' if s['persistent'] else 'false'}\n"
             f"Unit={s['serviceName']}\n\n[Install]\nWantedBy=timers.target\n")
    (unit_dir / s["serviceName"]).write_text(service)
    (unit_dir / s["timerName"]).write_text(timer)
    print("wrote", unit_dir / s["serviceName"], "and", unit_dir / s["timerName"])
    code, out, err = run(["systemctl", "--user", "daemon-reload"], os.environ.copy(), 60)
    print("daemon-reload exit", code, err.strip())
    if enable:
        code, out, err = run(["systemctl", "--user", "enable", "--now", s["timerName"]],
                             os.environ.copy(), 60)
        print("enable exit", code, err.strip())
    return code if code else 0


def main():
    ap = argparse.ArgumentParser(prog="watcher.py")
    ap.add_argument("--config", default=DEFAULT_CONFIG)
    sub = ap.add_subparsers(dest="cmd", required=True)
    r = sub.add_parser("run")
    r.add_argument("--dry-run", action="store_true")
    sub.add_parser("test-outside")
    i = sub.add_parser("install")
    i.add_argument("--enable", action="store_true")
    a = ap.parse_args()
    cfg = load_config(a.config)
    if a.cmd == "run":
        return cmd_run(cfg, a.dry_run)
    if a.cmd == "test-outside":
        return cmd_test_outside(cfg)
    return cmd_install(cfg, a.enable)


if __name__ == "__main__":
    sys.exit(main())
