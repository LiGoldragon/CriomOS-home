"""Exercise the installed watcher logic with the declared route and journal format."""
import runpy
import sys
from datetime import timedelta
from unittest.mock import Mock, patch

watcher_path, config_path = sys.argv[1:]
watcher = runpy.run_path(watcher_path)
config = watcher["load_config"](config_path)
when = watcher["now"]() - timedelta(minutes=config["operatorBeat"]["graceMinutes"] + 1)
date = when.isoformat(timespec="seconds")
# A row after Next's row must not win; a refusal on Next is not an admission.
journal = "\n".join(
    [
        f"{date} host field-operator-heartbeat-next[42]: SendAccepted.{{ n3xt 17 Queued }}",
        f"{date} host field-operator-heartbeat-next[43]: Down.{{ Operation Heartbeat }}",
        f"{date} host flow[44]: SendAccepted.{{ olda 18 Queued }}",
    ]
)
env = {"XDG_CONFIG_HOME": "/home/li/.config/nexus-v0810"}


def expect(probe_or_answer, reply, check, *args):
    run = Mock(return_value=(0, reply, ""))
    with patch.dict(check.__globals__, {"run": run}):
        result = check(config, env, *args)
        run.assert_called_once_with(
            [config["commands"]["flow"], probe_or_answer],
            env,
            config["flow"]["timeoutSeconds"],
        )
        return result


last_beat = watcher["last_beat"]
with patch.dict(last_beat.__globals__, {"run": lambda *unused: (0, journal, "")}):
    beat, why = last_beat(config, env)
assert not why and beat is not None and beat[0] == "n3xt", (beat, why)
beat_id, sent = beat
assert expect(
    config["flow"]["probe"], "Current.Awake.abc123", watcher["check_flow"]
)[0]
# Compatibility evidence for the legacy watcher only; it is not a 0.98 witness.
for reply, expected in (
    ("Answered.Result.«beat completed»", "answered"),
    ("AnswerRejected.Open", "unanswered"),
    ("AnswerRejected.UnknownRequest", "unknown:AnswerRejected.UnknownRequest"),
):
    assert expect("Answer." + beat_id, reply, watcher["beat_state"], beat_id, sent) == expected
