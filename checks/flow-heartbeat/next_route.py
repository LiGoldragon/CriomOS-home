"""The outside watcher probes Flow and never reads retired heartbeat state."""
import json
from pathlib import Path
import runpy
import sys
from tempfile import TemporaryDirectory
from unittest.mock import Mock, patch

watcher_path, config_path = sys.argv[1:]
watcher = runpy.run_path(watcher_path)
config = watcher["load_config"](config_path)
run_watch = watcher["cmd_run"]
probe = [config["commands"]["flow"], config["flow"]["probe"]]
legacy_state = {"flow": None, "beats": {"old": {"prompted": False}}}
with TemporaryDirectory() as root:
    state_path = Path(root) / "state.json"
    state_path.write_text(json.dumps(legacy_state))
    assert watcher["load_state"]({"paths": {"state": state_path}}) == {"flow": None}

healthy = Mock(return_value=(0, "ListedWithIds.[ { { Main Direction System } Awake.abc123 } ]", ""))
outside = Mock()
with patch.dict(run_watch.__globals__, {
    "run": healthy,
    "start_outside": outside,
    "load_state": lambda cfg: legacy_state.copy(),
    "append_run_log": Mock(),
}):
    assert run_watch(config, dry=True) == 0
healthy.assert_called_once()
assert healthy.call_args.args[0] == probe
outside.assert_not_called()

pane = {"pane_id": "direction", "display_agent": config["panes"]["directionTitle"]}
unhealthy = Mock(side_effect=[
    (124, "", "timeout"),
    (0, json.dumps({"result": {"agents": [pane]}}), ""),
    (0, "", ""),
])
outside = Mock(return_value={"exit": 0, "log": "fixture"})
save_state = Mock()
with patch.dict(run_watch.__globals__, {
    "run": unhealthy,
    "start_outside": outside,
    "load_state": lambda cfg: legacy_state.copy(),
    "save_state": save_state,
    "append_run_log": Mock(),
}):
    assert run_watch(config, dry=False) == 0
assert [call.args[0] for call in unhealthy.call_args_list] == [
    probe,
    [config["helper"]["path"], "agent", "list"],
    [config["helper"]["path"], "agent", "prompt", "direction",
     config["messages"]["directionPrompt"]],
]
outside.assert_called_once_with(config, False, "Flow did not answer the probe (timeout)", False)
assert save_state.call_args.args[1]["flow"]["prompted"]
