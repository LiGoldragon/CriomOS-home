# The hold of the Flow cutover window: ten user units and the two system units
# (harness-update.timer, home-manager-li.service), through Home activation,
# a held due time, a reboot and a system switch, both ways.
# Names in capitals (USER, UID, HOME, FALLBACK_HOME, CANDIDATE_HOME, HOLD,
# FLOW_STUB, STALE_TIMER, STALE_SERVICE, COMPENSATOR_TIMER, COMPENSATOR_SERVICE,
# CLIENT_DIRECTORY, STUB_DIRECTORY, FAST_CALENDAR, COMPENSATOR_LOG,
# HARNESS_UPDATE_LOG) come from the flake's preamble.
import shlex

RUNTIME = f"/run/user/{UID}"
SESSION = f"XDG_RUNTIME_DIR={RUNTIME} DBUS_SESSION_BUS_ADDRESS=unix:path={RUNTIME}/bus"
UNITS = f"{HOME}/.config/systemd/user"
CONTROL = f"{HOME}/.config/systemd/user.control"
CALLS = f"{STUB_DIRECTORY}/calls.log"
STATUS = f"{STUB_DIRECTORY}/status"
DROP_IN = "hold-0984.conf"

BEAT_SERVICE = "field-operator-heartbeat.service"
BEAT_TIMER = "field-operator-heartbeat.timer"
WATCHER_SERVICE = "flow-outside-watcher.service"
WATCHER_TIMER = "flow-outside-watcher.timer"
STALE_SERVICE_UNIT = "field-operator-twenty-minute.service"
STALE_TIMER_UNIT = "field-operator-twenty-minute.timer"
COMP_SERVICE = "flow-refresh-compensator.service"
COMP_TIMER = "flow-refresh-compensator.timer"
TRANSIENT = "field-operator-heartbeat-twenty"
TRANSIENT_TIMER = f"{TRANSIENT}.timer"
TRANSIENT_SERVICE = f"{TRANSIENT}.service"
# The ten user units of p4-hold.md's table.
HELD = [
    BEAT_SERVICE, BEAT_TIMER, WATCHER_SERVICE, WATCHER_TIMER,
    TRANSIENT_TIMER, TRANSIENT_SERVICE, STALE_TIMER_UNIT, STALE_SERVICE_UNIT,
    COMP_TIMER, COMP_SERVICE,
]
# The four timers D4b stops, which may be active.
ACTIVE_TIMERS = [BEAT_TIMER, WATCHER_TIMER, TRANSIENT_TIMER, COMP_TIMER]
HELD_SERVICES = [BEAT_SERVICE, WATCHER_SERVICE, TRANSIENT_SERVICE, STALE_SERVICE_UNIT, COMP_SERVICE]
# The units that have a fragment of their own, so show reads their drop-ins.
FILE_UNITS = [u for u in HELD if not u.startswith(TRANSIENT)]
BEAT_PREFIX = "Send.{ { Operation Heartbeat } Notice.«"
BEAT_SUFFIX = "» }"

SYSTEM_CONTROL = "/etc/systemd/system.control"
HU_TIMER = "harness-update.timer"
HU_SERVICE = "harness-update.service"
HU_STAMP = "/var/lib/systemd/timers/stamp-harness-update.timer"
HM_UNIT = "home-manager-li.service"
SYSTEM_HELD = [HU_TIMER, HM_UNIT]

COUNTS = {"total": 0}
FAILURES: list[str] = []
STATE: dict = {}
SWITCH_CODES: dict[str, int] = {}


def as_user(command: str) -> str:
    return f"runuser -u {USER} -- env HOME={HOME} USER={USER} LOGNAME={USER} {SESSION} bash -c {shlex.quote(command)}"


def user_succeed(command: str) -> str:
    return machine.succeed(as_user(command))


def user_execute(command: str) -> tuple[int, str]:
    return machine.execute(as_user(command))


def show(unit: str, prop: str) -> str:
    return user_succeed(f"systemctl --user show -P {prop} {unit}").strip()


def check(ok: bool, message: str) -> None:
    # A failing check is kept and counted; the run goes on, so that all the
    # evidence is collected, and the script fails at its end.
    COUNTS["total"] += 1
    print(("PASS " if ok else "FAIL ") + message)
    if not ok:
        FAILURES.append(message)


def calls() -> list[str]:
    text = machine.succeed(f"cat {CALLS}")
    return [line for line in text.split("\n") if line != ""]


def print_calls(label: str) -> list[str]:
    lines = calls()
    print(f"-- stub log ({label}): {len(lines)} line(s)")
    for line in lines:
        print(f"   {line}")
    return lines


def now() -> str:
    return machine.succeed("date +%s").strip()


def journal(unit: str, since: str) -> str:
    # `boot` reads this boot's journal; a number reads from that epoch second.
    window = "-b" if since == "boot" else f"--since @{since}"
    return machine.succeed(f"journalctl --no-pager -o cat {window} USER_UNIT={unit} || true")


def lines_of(path: str) -> int:
    return int(machine.succeed(f"wc -l < {path}").strip())


def readback(label: str, units: list[str]) -> None:
    print(f"-- readback ({label})")
    for unit in units:
        state = user_succeed(
            f"systemctl --user show -p LoadState,ActiveState,SubState,Result,ConditionResult,"
            f"ConditionTimestampMonotonic,ExecMainStartTimestampMonotonic,DropInPaths {unit}"
        )
        print(f"   {unit}: " + " ".join(state.split("\n")))


def activate(label: str, home: str) -> int:
    # As Lojix activates a Home: a transient user service, driver version 1,
    # then the profile set. VERBOSE only makes sd-switch print its plan.
    command = (
        "systemd-run --user --wait --pipe --collect --quiet --service-type=exec "
        "--expand-environment=no --setenv=TMPDIR=/tmp --setenv=XDG_RUNTIME_DIR "
        f"--setenv=DBUS_SESSION_BUS_ADDRESS --setenv=VERBOSE=1 -- {home}/activate --driver-version 1"
    )
    status, output = user_execute(command + " 2>&1")
    print(f"== activation {label}: {home}\n{output}\n== activation {label}: exit {status}")
    if status == 0:
        user_succeed(f"nix-env -p {HOME}/.local/state/nix/profiles/home-manager --set {home}")
    return status


def hold(unit: str) -> None:
    user_succeed(f"mkdir -p {CONTROL}/{unit}.d && install -m644 {HOLD} {CONTROL}/{unit}.d/{DROP_IN}")


def release(unit: str) -> None:
    user_succeed(f"rm {CONTROL}/{unit}.d/{DROP_IN}")


def daemon_reload() -> None:
    user_succeed("systemctl --user daemon-reload")


def drop_in_file(unit: str) -> bool:
    return user_execute(f"test -f {CONTROL}/{unit}.d/{DROP_IN}")[0] == 0


def check_drop_in(unit: str, present: bool) -> None:
    path = f"{CONTROL}/{unit}.d/{DROP_IN}"
    on_disk = drop_in_file(unit)
    if unit in FILE_UNITS and show(unit, "LoadState") != "not-found":
        paths = show(unit, "DropInPaths")
        print(f"   DropInPaths {unit}: {paths!r}")
        loaded = path in paths.split(" ")
    else:
        # A transient unit that is gone, or a unit the active Home no longer
        # declares (the watcher, after the candidate), is not loaded, so it shows
        # no drop-in: the file on disk is what holds it.
        loaded = on_disk
    if present:
        check(on_disk and loaded, f"{unit} carries the hold drop-in")
    else:
        check((not on_disk) and (not loaded), f"{unit} no longer carries the hold drop-in")


def condition_mark(unit: str) -> int:
    return int(show(unit, "ConditionTimestampMonotonic") or "0")


def exec_marks() -> dict[str, str]:
    return {unit: show(unit, "ExecMainStartTimestampMonotonic") for unit in HELD_SERVICES}


def check_held(label: str, since: str) -> None:
    exec_baseline = STATE["exec"]
    readback(label, HELD)
    for unit in HELD:
        check(show(unit, "ActiveState") == "inactive", f"{label}: {unit} is inactive")
    check(print_calls(label) == [], f"{label}: the stub Flow CLI was never called")
    comp_lines = lines_of(COMPENSATOR_LOG)
    check(comp_lines == STATE["compensator_lines"], f"{label}: the compensator log gained no line ({comp_lines})")
    for unit in HELD_SERVICES:
        mark = show(unit, "ExecMainStartTimestampMonotonic")
        check(mark == exec_baseline[unit], f"{label}: {unit} had no ExecMain start ({mark} == {exec_baseline[unit]})")
        lines = journal(unit, since)
        started = [line for line in lines.split("\n") if line.startswith(("Starting ", "Started ", "Finished "))]
        check(started == [], f"{label}: the journal shows no start of {unit} {started}")
    for unit in HELD:
        check(drop_in_file(unit), f"{label}: the user drop-in of {unit} is present")


def check_skipped(label: str, unit: str, before: int) -> None:
    after = condition_mark(unit)
    result = show(unit, "ConditionResult")
    print(f"   {unit}: ConditionResult={result} ConditionTimestampMonotonic {before} -> {after}")
    check(after > before and result == "no", f"{label}: a start of {unit} was attempted and skipped by its condition")


# ------------------------------------------------------- the system-side guards
def system_show(unit: str, prop: str) -> str:
    return machine.succeed(f"systemctl --timestamp=us show -P {prop} {unit}").strip()


def hu_state() -> dict:
    return {
        "active": system_show(HU_TIMER, "ActiveState"),
        "last": system_show(HU_TIMER, "LastTriggerUSec"),
        "stamp": machine.succeed(f"stat -c %y {HU_STAMP}").strip(),
        "stamp_epoch": int(machine.succeed(f"stat -c %Y {HU_STAMP}").strip()),
        "lines": lines_of(HARNESS_UPDATE_LOG),
        "dropins": system_show(HU_TIMER, "DropInPaths"),
        "mark": int(system_show(HU_TIMER, "ConditionTimestampMonotonic") or "0"),
        "condition": system_show(HU_TIMER, "ConditionResult"),
    }


def hm_state() -> dict:
    return {
        "active": system_show(HM_UNIT, "ActiveState"),
        "invocation": system_show(HM_UNIT, "InvocationID"),
        "exec": system_show(HM_UNIT, "ExecMainStartTimestampMonotonic"),
        "result": system_show(HM_UNIT, "Result"),
        "dropins": system_show(HM_UNIT, "DropInPaths"),
        "mark": int(system_show(HM_UNIT, "ConditionTimestampMonotonic") or "0"),
        "condition": system_show(HM_UNIT, "ConditionResult"),
    }


def system_hold(unit: str) -> None:
    machine.succeed(f"mkdir -p {SYSTEM_CONTROL}/{unit}.d && install -m644 {HOLD} {SYSTEM_CONTROL}/{unit}.d/{DROP_IN}")


def system_drop_in(unit: str) -> bool:
    return machine.execute(f"test -f {SYSTEM_CONTROL}/{unit}.d/{DROP_IN}")[0] == 0


def system_guard(label: str, rebooted: bool = False, attempted: bool = False) -> None:
    """After a step: the timer is inactive and untriggered; the service log is
    unchanged; home-manager-li.service did not run; the ten user units did not
    start. After a reboot the manager is new: what a new manager cannot carry is
    checked against `never ran in this boot`, and the literal comparison is kept."""
    hu0 = STATE["hu"]
    hm0 = STATE["hm"]
    hu = hu_state()
    hm = hm_state()
    print(f"-- system guard ({label})\n   harness-update.timer: {hu}\n   home-manager-li.service: {hm}")
    check(hu["active"] == "inactive", f"{label}: {HU_TIMER} is inactive")
    if rebooted:
        # A new manager loads a timer's last trigger only when the timer starts
        # (systemd v262, timer_start): a held timer reads it blank in the new
        # boot, and the stamp below is what carries across the reboot.
        check(hu["last"] in ("", "n/a"), f"{label}: LastTriggerUSec is blank in the new boot, no trigger ({hu0['last']!r} -> {hu['last']!r})")
    else:
        check(hu["last"] == hu0["last"], f"{label}: LastTriggerUSec unchanged ({hu0['last']!r} -> {hu['last']!r})")
    check(hu["stamp"] == hu0["stamp"], f"{label}: the stamp's mtime is unchanged ({hu0['stamp']} -> {hu['stamp']})")
    check(hu["lines"] == hu0["lines"], f"{label}: the harness-update log gained no line ({hu0['lines']} -> {hu['lines']})")
    check(system_drop_in(HU_TIMER) and f"{SYSTEM_CONTROL}/{HU_TIMER}.d/{DROP_IN}" in hu["dropins"].split(" "),
          f"{label}: {HU_TIMER} carries the system hold")
    check(hm["active"] == "inactive", f"{label}: {HM_UNIT} is inactive")
    check(system_drop_in(HM_UNIT) and f"{SYSTEM_CONTROL}/{HM_UNIT}.d/{DROP_IN}" in hm["dropins"].split(" "),
          f"{label}: {HM_UNIT} carries the system hold")
    if rebooted:
        check(hm["exec"] == "0", f"{label}: {HM_UNIT} has no ExecMain start in this boot ({hm['exec']})")
        check(hm["invocation"] == "", f"{label}: {HM_UNIT} has no InvocationID in this boot ({hm['invocation']!r}; before: {hm0['invocation']!r})")
        boot_log = machine.succeed("journalctl -b --no-pager -o cat -t hm-activate-li || true").strip()
        check(boot_log == "" or "No entries" in boot_log, f"{label}: no hm-activate-li line in this boot's journal ({boot_log!r})")
    else:
        check(hm["invocation"] == hm0["invocation"], f"{label}: {HM_UNIT} InvocationID unchanged ({hm0['invocation']!r} -> {hm['invocation']!r})")
        check(hm["exec"] == hm0["exec"], f"{label}: {HM_UNIT} ExecMainStartTimestampMonotonic unchanged ({hm0['exec']} -> {hm['exec']})")
    if attempted:
        check(hu["mark"] > STATE["hu_mark"] and hu["condition"] == "no",
              f"{label}: a start of {HU_TIMER} was attempted and skipped ({STATE['hu_mark']} -> {hu['mark']}, {hu['condition']})")
        check(hm["mark"] > STATE["hm_mark"] and hm["condition"] == "no",
              f"{label}: a start of {HM_UNIT} was attempted and skipped ({STATE['hm_mark']} -> {hm['mark']}, {hm['condition']})")
    STATE["hu_mark"] = hu["mark"]
    STATE["hm_mark"] = hm["mark"]


def switch(label: str, toplevel: str) -> None:
    status, output = machine.execute(f"{toplevel}/bin/switch-to-configuration test 2>&1")
    print(f"== switch {label}: {toplevel}\n{output}\n== switch {label}: exit {status}")
    SWITCH_CODES[label] = status
    check(status == 0, f"{label}: switch-to-configuration exits 0 (it exited {status})")
    current = machine.succeed("readlink -f /run/current-system").strip()
    expected = machine.succeed(f"readlink -f {toplevel}").strip()
    check(current == expected, f"{label}: /run/current-system is {expected} ({current})")


def wait_for_user_manager() -> str:
    machine.wait_for_unit(f"user@{UID}.service")
    machine.wait_until_succeeds(f"test -S {RUNTIME}/bus")
    return user_execute("systemctl --user is-system-running --wait")[1].strip()


# ---------------------------------------------------------------- the machine
machine.wait_for_unit("multi-user.target")
manager = wait_for_user_manager()
print(f"user manager: {manager}")
check(manager in ("running", "degraded"), "the user manager runs, so Home activation runs sd-switch")
user_succeed(f"mkdir -p {HOME}/.local/state/nix/profiles {STUB_DIRECTORY} {HOME}/.local/bin {CLIENT_DIRECTORY}")
user_succeed(f"install -m755 {FLOW_STUB} {CLIENT_DIRECTORY}/flow && install -m755 {FLOW_STUB} {HOME}/.local/bin/flow")
user_succeed(f": > {CALLS}")
print(machine.succeed("systemctl --version | head -1"))
BASE = machine.succeed("readlink -f /run/current-system").strip()
SECOND = f"{BASE}/specialisation/second"
print(f"base generation {BASE}\nsecond generation {SECOND}")
check(machine.execute(f"test -x {BASE}/bin/switch-to-configuration && test -x {SECOND}/bin/switch-to-configuration")[0] == 0,
      "the base generation and its specialisation both carry switch-to-configuration")

# ------------------------------------- 0. control: home-manager-li.service, unheld
with subtest("0. control: home-manager-li.service runs at boot and activates the embedded Home"):
    print(machine.succeed(f"systemctl cat {HM_UNIT}"))
    state = hm_state()
    print(f"   {HM_UNIT}: {state}")
    check(state["dropins"] == "", f"control: {HM_UNIT} carries no drop-in")
    check(state["exec"] != "0", f"control: {HM_UNIT} ran at boot (ExecMain start {state['exec']})")
    check(state["invocation"] != "", f"control: {HM_UNIT} has an InvocationID ({state['invocation']})")
    check(state["result"] == "success", f"control: {HM_UNIT} result is success")
    check(system_show(HM_UNIT, "ExecMainStatus") == "0", f"control: {HM_UNIT} exited 0")
    check(system_show(HM_UNIT, "User") == USER, f"control: {HM_UNIT} runs as {USER}")
    check(system_show(HM_UNIT, "PrivateTmp") == "yes", f"control: {HM_UNIT} has PrivateTmp")
    check(system_show(HM_UNIT, "RemainAfterExit") == "no", f"control: {HM_UNIT} has RemainAfterExit false")
    check(system_show(HM_UNIT, "TimeoutStartUSec") == "20min", f"control: {HM_UNIT} has TimeoutStartSec 20min")
    print(machine.succeed("journalctl -b --no-pager -o cat -t hm-activate-li || true"))
    embedded = machine.succeed(f"readlink -f {FALLBACK_HOME}/home-files/.config/systemd/user/{BEAT_TIMER}").strip()
    placed = machine.succeed(f"readlink -f {UNITS}/{BEAT_TIMER}").strip()
    print(f"   embedded {embedded}\n   placed   {placed}")
    check(placed == embedded, "control: the heartbeat timer unit on disk is the embedded (fallback) Home's")
    check(show(BEAT_TIMER, "ActiveState") == "active", "control: the heartbeat timer was started (by the boot activation)")
    check(show(WATCHER_TIMER, "ActiveState") == "active", "control: the outside watcher timer was started too")

    # Restore the test's starting state: no Home placed, no user timer running.
    user_succeed(f"systemctl --user stop {BEAT_TIMER} {WATCHER_TIMER}")
    machine.succeed(
        f"find {HOME} -xdev -type l -lname '/nix/store/*' -delete"
        f" && rm -rf {HOME}/.local/state/home-manager {HOME}/.config/systemd"
    )
    daemon_reload()
    leftovers = machine.succeed(f"find {HOME} -xdev -type l -lname '/nix/store/*'").strip()
    check(leftovers == "", f"control: no store link is left under {HOME} ({leftovers!r})")
    check(show(BEAT_TIMER, "LoadState") == "not-found", "control: the starting state is restored (no heartbeat timer unit)")

# ----------------------------------------- 0b. harness-update seeded, then held
with subtest("0b. harness-update.timer: one real elapse, then the real guard"):
    print(machine.succeed(f"systemctl cat {HU_TIMER} {HU_SERVICE}"))
    check(system_show(HU_TIMER, "Persistent") == "yes", f"{HU_TIMER} is Persistent")
    machine.wait_until_succeeds(f"test -s {HARNESS_UPDATE_LOG}", timeout=300)
    # Hold at once: the drop-in, daemon-reload, stop.
    system_hold(HU_TIMER)
    machine.succeed("systemctl daemon-reload")
    machine.succeed(f"systemctl stop {HU_TIMER}")
    check(system_show(HU_SERVICE, "ActiveState") == "inactive", f"seed: {HU_SERVICE} reached its terminal")
    check(system_show(HU_SERVICE, "Result") == "success", f"seed: {HU_SERVICE} result is success")
    hu = hu_state()
    print(f"   seeded: {hu}")
    print(machine.succeed(f"ls -la --time-style=full-iso /var/lib/systemd/timers/; cat {HARNESS_UPDATE_LOG}"))
    check(hu["lines"] >= 1, f"seed: the timer elapsed unheld ({hu['lines']} log line(s))")
    check(hu["last"] not in ("", "n/a"), f"seed: LastTriggerUSec is set ({hu['last']!r})")
    check(hu["active"] == "inactive", f"seed: {HU_TIMER} is held and inactive")
    check(f"{SYSTEM_CONTROL}/{HU_TIMER}.d/{DROP_IN}" in hu["dropins"].split(" "), f"seed: {HU_TIMER} carries the system hold")
    STATE["hu"] = hu
    STATE["hu_mark"] = hu["mark"]

    system_hold(HM_UNIT)
    machine.succeed("systemctl daemon-reload")
    hm = hm_state()
    print(f"   {HM_UNIT} held: {hm}")
    check(f"{SYSTEM_CONTROL}/{HM_UNIT}.d/{DROP_IN}" in hm["dropins"].split(" "), f"{HM_UNIT} carries the system hold")
    STATE["hm"] = hm
    STATE["hm_mark"] = hm["mark"]
    # The harness-update timer is stopped, so the daemon-reload did not touch it.
    system_guard("0b held")

# ---------------------------------------------- 1. control: no hold, fallback
with subtest("1. control: the fallback Home with no user hold starts both timers"):
    status = activate("1 fallback, no hold", FALLBACK_HOME)
    check(status == 0, "step 1: fallback activation exits 0")
    readback("1 after activation", [BEAT_TIMER, WATCHER_TIMER, BEAT_SERVICE, WATCHER_SERVICE])
    for unit in [BEAT_TIMER, WATCHER_TIMER]:
        check(show(unit, "ActiveState") == "active", f"step 1: {unit} was started by the activation")

# ------------------------------------------- 2. the stale and the compensator
with subtest("2. the stale hand-left timer and the compensator, hand-placed"):
    print(f"the fast calendar is {FAST_CALENDAR} here (every 5 s), for *-*-* *:09,29,49:00 on Ouranos")
    user_succeed(
        f"mkdir -p {UNITS}/timers.target.wants"
        f" && install -m644 {STALE_TIMER} {UNITS}/{STALE_TIMER_UNIT}"
        f" && install -m644 {STALE_SERVICE} {UNITS}/{STALE_SERVICE_UNIT}"
        f" && ln -s ../{STALE_TIMER_UNIT} {UNITS}/timers.target.wants/{STALE_TIMER_UNIT}"
        f" && install -m644 {COMPENSATOR_TIMER} {UNITS}/{COMP_TIMER}"
        f" && install -m644 {COMPENSATOR_SERVICE} {UNITS}/{COMP_SERVICE}"
        f" && ln -s ../{COMP_TIMER} {UNITS}/timers.target.wants/{COMP_TIMER}"
        f" && : > {COMPENSATOR_LOG}"
    )
    daemon_reload()
    print(user_succeed(f"ls -la {UNITS} {UNITS}/timers.target.wants"))
    for unit in [STALE_TIMER_UNIT, COMP_TIMER]:
        enabled = user_execute(f"systemctl --user is-enabled {unit}")[1].strip()
        print(f"   is-enabled {unit}: {enabled}")
        check(enabled == "enabled", f"step 2: {unit} is enabled by its link")
    check(show(STALE_TIMER_UNIT, "ActiveState") == "inactive", "step 2: the stale timer is not running yet")
    # The compensator is running, as a login would leave it.
    user_succeed(f"systemctl --user start {COMP_TIMER}")
    check(show(COMP_TIMER, "ActiveState") == "active", "step 2: the compensator timer is running")

# ------------------------------------------------------------- 3. D4b: quiescence
with subtest("3. D4b: ten drop-ins, daemon-reload, stop the active timers, check quiescence"):
    print(f"the transient timer's calendar is {FAST_CALENDAR} here (every 5 s), for *-*-* *:09,29,49:00 on Ouranos")
    user_succeed(
        f"systemd-run --user --unit={TRANSIENT} --on-calendar='{FAST_CALENDAR}'"
        " --timer-property=AccuracySec=1s --timer-property=RemainAfterElapse=no"
        f" /run/current-system/sw/bin/systemctl --user start {BEAT_SERVICE}"
    )
    print(user_succeed(f"systemctl --user cat {TRANSIENT_TIMER} {TRANSIENT_SERVICE}"))
    # Before the hold, the four timers are active and keep firing.
    machine.wait_until_succeeds(f"test -s {CALLS} && test -s {COMPENSATOR_LOG}", timeout=60)
    for unit in ACTIVE_TIMERS:
        check(show(unit, "ActiveState") == "active", f"step 3 before the hold: {unit} is active")
    print_calls("step 3 before the hold")
    check(len(calls()) >= 1, "step 3 before the hold: the forwarder's timer reached the beat service and the stub")
    check(lines_of(COMPENSATOR_LOG) >= 1, "step 3 before the hold: the compensator ran")

    # D4b 1: the ten drop-ins, then daemon-reload.
    for unit in HELD:
        hold(unit)
    daemon_reload()
    for unit in HELD:
        check_drop_in(unit, True)
    # D4b 2: stop the four timers that may be active.
    user_succeed(f"systemctl --user stop {' '.join(ACTIVE_TIMERS)}")
    # D4b 3: every unit inactive; list-jobs names none; no service running.
    jobs = user_succeed("systemctl --user list-jobs 2>&1").strip()
    print(f"   list-jobs: {jobs!r}")
    for unit in HELD:
        check(show(unit, "ActiveState") == "inactive", f"D4b: {unit} is inactive")
    check(not any(unit in jobs for unit in HELD), "D4b: list-jobs names none of the ten units")
    for unit in HELD_SERVICES:
        check(show(unit, "SubState") != "running", f"D4b: {unit} is not running")
    # D4b 4: record ExecMainStartTimestampMonotonic, DropInPaths, ConditionResult.
    readback("D4b record", HELD)
    STATE["exec"] = exec_marks()
    print(f"   ExecMainStartTimestampMonotonic baseline: {STATE['exec']}")
    user_succeed(f": > {CALLS}")
    STATE["compensator_lines"] = lines_of(COMPENSATOR_LOG)
    since = now()

    # By hand and by the links, a start is skipped.
    beat_service_mark = condition_mark(BEAT_SERVICE)
    stale_mark = condition_mark(STALE_TIMER_UNIT)
    comp_timer_mark = condition_mark(COMP_TIMER)
    comp_service_mark = condition_mark(COMP_SERVICE)
    user_succeed(f"systemctl --user start {STALE_TIMER_UNIT} {COMP_TIMER} {COMP_SERVICE} {BEAT_SERVICE}")
    check_skipped("step 3", STALE_TIMER_UNIT, stale_mark)
    check_skipped("step 3", COMP_TIMER, comp_timer_mark)
    check_skipped("step 3", COMP_SERVICE, comp_service_mark)
    check_skipped("step 3", BEAT_SERVICE, beat_service_mark)
    machine.sleep(12)
    check_held("step 3", since)

# ---------------------------------- 3b. the system holds, over a due time and more
with subtest("3b. a held due time"):
    stamp_epoch = STATE["hu"]["stamp_epoch"]
    due = (stamp_epoch // 120 + 1) * 120
    print(f"   stamp at {stamp_epoch}; the next calendar elapse was due at {due} (now {now()})")
    machine.succeed(f"while [ $(date +%s) -lt {due + 4} ]; do sleep 1; done", timeout=400)
    check(int(now()) > due, "a due time of the held timer has passed")
    system_guard("3b after a held due time")

with subtest("3c. reboot: shutdown and start"):
    machine.shutdown()
    machine.start()
    machine.wait_for_unit("multi-user.target")
    manager = wait_for_user_manager()
    print(f"user manager after the reboot: {manager}")
    check(manager in ("running", "degraded"), "3c: the user manager runs after the reboot")
    print(machine.succeed("uptime; journalctl -b --no-pager -o cat -u home-manager-li.service -u harness-update.timer | head -20 || true"))
    STATE["hu_mark"] = 0
    STATE["hm_mark"] = 0
    system_guard("3c after the reboot", rebooted=True, attempted=True)
    # A new manager has not loaded the timer's last trigger (it does so when the
    # timer starts), and the unit has had no invocation: these read blank or
    # zero, and are the baseline of the steps that follow in this boot.
    print(f"   LastTriggerUSecMonotonic after the reboot: {system_show(HU_TIMER, 'LastTriggerUSecMonotonic')!r}")
    check(system_show(HU_TIMER, "LastTriggerUSecMonotonic") in ("", "0"), "3c: no trigger of this boot is recorded on the timer")
    STATE["hu"] = dict(STATE["hu"], last=hu_state()["last"])
    STATE["hm"] = dict(STATE["hm"], invocation=hm_state()["invocation"], exec=hm_state()["exec"])
    # The ten user units did not start at this boot, either.
    STATE["exec"] = exec_marks()
    for unit, mark in STATE["exec"].items():
        check(mark == "0", f"3c: {unit} has no ExecMain start in this boot ({mark})")
    check_held("3c after the reboot", "boot")
    for unit in [STALE_TIMER_UNIT, COMP_TIMER, BEAT_TIMER, WATCHER_TIMER]:
        print(f"   {unit}: ConditionResult={show(unit, 'ConditionResult')} ConditionTimestampMonotonic={condition_mark(unit)}")
    check(machine.succeed("readlink -f /run/current-system").strip() == BASE, "3c: the VM booted the base generation")

with subtest("3d. system switch to the second generation, and back"):
    switch("3d switch to second", SECOND)
    check(machine.execute("systemctl is-active fixture-second.service")[0] == 0, "3d: the second generation's own unit is active")
    check(machine.succeed(f"systemctl cat {HU_TIMER}").count("second generation") == 1, "3d: the second generation's timer text is live")
    since = now()
    system_guard("3d after the switch to second", attempted=True)
    check_held("3d after the switch to second", since)

    switch("3e switch back to base", BASE)
    check(machine.execute("systemctl is-active fixture-second.service")[0] != 0, "3e: the second generation's own unit is gone")
    check(machine.succeed(f"systemctl cat {HU_TIMER}").count("second generation") == 0, "3e: the base generation's timer text is live")
    since = now()
    system_guard("3e after the switch back", attempted=True)
    check_held("3e after the switch back", since)

# ------------------------------------------------------------ 4. D8: candidate
with subtest("4. D8: the candidate Home activates through the hold"):
    since = now()
    beat_timer_mark = condition_mark(BEAT_TIMER)
    status = activate("4 D8 candidate", CANDIDATE_HOME)
    check(status == 0, "step 4: candidate activation exits 0")
    machine.sleep(15)
    check_skipped("step 4", BEAT_TIMER, beat_timer_mark)
    print(journal(BEAT_TIMER, since))
    check_held("step 4", since)
    system_guard("step 4 after the candidate Home")

# ------------------------------------------------------- 5. way back: fallback
with subtest("5. way back: the fallback Home activates through the hold"):
    since = now()
    beat_timer_mark = condition_mark(BEAT_TIMER)
    watcher_timer_mark = condition_mark(WATCHER_TIMER)
    status = activate("5 way back fallback", FALLBACK_HOME)
    check(status == 0, "step 5: fallback activation exits 0")
    machine.sleep(15)
    check_skipped("step 5", BEAT_TIMER, beat_timer_mark)
    check_skipped("step 5", WATCHER_TIMER, watcher_timer_mark)
    print(journal(BEAT_TIMER, since))
    print(journal(WATCHER_TIMER, since))
    check_held("step 5", since)
    system_guard("step 5 after the fallback Home")

# --------------------------------------------- 6. candidate again; D13 release
with subtest("6. candidate again, then the D13 isolated release of the heartbeat service"):
    since = now()
    beat_timer_mark = condition_mark(BEAT_TIMER)
    status = activate("6 candidate again", CANDIDATE_HOME)
    check(status == 0, "step 6: candidate activation exits 0")
    machine.sleep(10)
    check_skipped("step 6", BEAT_TIMER, beat_timer_mark)
    check_held("step 6", since)
    system_guard("step 6 after the candidate Home again")
    # D13 1: every other unit stays held; no job pending or running.
    jobs = user_succeed("systemctl --user list-jobs 2>&1").strip()
    print(f"   list-jobs: {jobs!r}")
    check(jobs == "No jobs running.", "step 6: no job is pending before the release")
    for unit in [TRANSIENT_SERVICE, COMP_SERVICE, COMP_TIMER]:
        check(show(unit, "Job") == "" and show(unit, "ActiveState") == "inactive",
              f"step 6: {unit} has no job pending or running")
    # D13 2: remove the service's drop-in alone, daemon-reload.
    release(BEAT_SERVICE)
    daemon_reload()
    check_drop_in(BEAT_SERVICE, False)
    for unit in HELD:
        if unit != BEAT_SERVICE:
            check_drop_in(unit, True)
    # D13 3: one start of the service.
    status, output = user_execute(f"systemctl --user start {BEAT_SERVICE}")
    print(f"   start {BEAT_SERVICE}: exit {status} {output}")
    readback("step 6 after release", [BEAT_SERVICE, BEAT_TIMER])
    check(status == 0, "step 6: the released heartbeat service runs and succeeds")
    lines = print_calls("step 6")
    check(len(lines) == 1, "step 6: the stub Flow CLI was called exactly once")
    client, _, request = (lines[0] if lines else "").partition("\t")
    check(client == f"{CLIENT_DIRECTORY}/flow", "step 6: the beat went through the main Nexus client")
    check(
        request.startswith(BEAT_PREFIX) and request.endswith(BEAT_SUFFIX),
        "step 6: the call is the candidate's beat, Send.{ { Operation Heartbeat } Notice.«…» }",
    )
    check(show(BEAT_SERVICE, "Result") == "success", "step 6: the heartbeat service's result is success")
    for unit in HELD:
        if unit != BEAT_SERVICE:
            check(drop_in_file(unit), f"step 6: after the call, the drop-in of {unit} is still in place")
    for unit in HELD:
        if unit != BEAT_SERVICE:
            check(show(unit, "ActiveState") == "inactive", f"step 6: after the call, {unit} is still inactive")
    check(lines_of(COMPENSATOR_LOG) == STATE["compensator_lines"], "step 6: the compensator did not run")
    system_guard("step 6 after the D13 call")

# ---------------------------------------------------- 7. re-hold; failure path
with subtest("7. re-hold, then the failure path"):
    hold(BEAT_SERVICE)
    daemon_reload()
    check_drop_in(BEAT_SERVICE, True)
    mark = condition_mark(BEAT_SERVICE)
    user_succeed(f"systemctl --user start {BEAT_SERVICE}")
    check_skipped("step 7 re-held", BEAT_SERVICE, mark)
    check(len(print_calls("step 7 re-held")) == 1, "step 7: still exactly one stub call")

    user_succeed(f"echo 1 > {STATUS}")
    release(BEAT_SERVICE)
    daemon_reload()
    check_drop_in(BEAT_SERVICE, False)
    status, output = user_execute(f"systemctl --user start {BEAT_SERVICE}")
    print(f"   start {BEAT_SERVICE} against a failing client: exit {status} {output}")
    readback("step 7 failure", [BEAT_SERVICE])
    check(status != 0, "step 7: the start against a failing client fails")
    check(show(BEAT_SERVICE, "ActiveState") == "failed", "step 7: the heartbeat service is failed")
    check(len(print_calls("step 7 failure")) == 2, "step 7: the failing run made one more stub call")

    hold(BEAT_SERVICE)
    daemon_reload()
    check_drop_in(BEAT_SERVICE, True)
    mark = condition_mark(BEAT_SERVICE)
    status, output = user_execute(f"systemctl --user start {BEAT_SERVICE}")
    print(f"   start {BEAT_SERVICE} re-held after the failure: exit {status} {output}")
    readback("step 7 re-held after failure", [BEAT_SERVICE])
    check(status == 0, "step 7: the start of the re-held service succeeds as a skip")
    check_skipped("step 7 re-held after failure", BEAT_SERVICE, mark)
    check(len(print_calls("step 7 re-held after failure")) == 2, "step 7: the count is unchanged")

# --------------------------------------------------------- 8. release the timer
with subtest("8. release the heartbeat timer"):
    user_succeed(f"echo 0 > {STATUS}")
    release(BEAT_TIMER)
    daemon_reload()
    check_drop_in(BEAT_TIMER, False)
    user_succeed(f"systemctl --user start {BEAT_TIMER}")
    readback("step 8", [BEAT_TIMER, BEAT_SERVICE])
    print(user_succeed(f"systemctl --user list-timers --all {BEAT_TIMER}"))
    check(show(BEAT_TIMER, "ActiveState") == "active", "step 8: the released heartbeat timer is active")
    check(len(print_calls("step 8")) == 2, "step 8: no further stub call")
    kept = [unit for unit in HELD if drop_in_file(unit)]
    print(f"   drop-ins still in place: {kept}")
    check(set(kept) == set(HELD) - {BEAT_TIMER},
          "step 8: the heartbeat timer's drop-in is gone; the other nine stay (the service's was put back by step 7)")
    never_resumed = [u for u in HELD if u not in (BEAT_SERVICE, BEAT_TIMER)]
    check(len(never_resumed) == 8 and all(u in kept for u in never_resumed),
          "step 8: the eight units D13 never resumes are all still held")
    system_guard("step 8 after the timer release")

# ------------------------------------- 9. release harness-update after a held due time
with subtest("9. release harness-update.timer after a held due time: one catch-up"):
    # Start the release early in the 120 s cycle, so that the next regular elapse is far.
    machine.succeed("while p=$(( $(date +%s) % 120 )); [ $p -lt 8 ] || [ $p -gt 20 ]; do sleep 1; done", timeout=400)
    t0 = int(now())
    boundary = (t0 // 120 + 1) * 120
    before = hu_state()
    print(f"   release at {t0}; the next regular elapse is at {boundary}; before: {before}")
    check(before["stamp_epoch"] < (t0 // 120) * 120, "9: a due time of the held timer has passed since its last run")
    check(before["active"] == "inactive" and before["lines"] == STATE["hu"]["lines"], "9: still inactive, no line gained before the release")
    machine.succeed(f"rm {SYSTEM_CONTROL}/{HU_TIMER}.d/{DROP_IN}")
    machine.succeed("systemctl daemon-reload")
    check(not system_drop_in(HU_TIMER), "9: the system drop-in is removed")
    check(system_show(HU_TIMER, "DropInPaths") == "", "9: the timer shows no drop-in after daemon-reload")
    check(system_show(HU_TIMER, "ActiveState") == "inactive", "9: the release alone does not start the timer")
    check(lines_of(HARNESS_UPDATE_LOG) == before["lines"], "9: the release alone made no run")
    started = int(now())
    machine.succeed(f"systemctl start {HU_TIMER}")
    machine.wait_until_succeeds(f"test $(wc -l < {HARNESS_UPDATE_LOG}) -eq {before['lines'] + 1}", timeout=60)
    machine.wait_until_succeeds(f"test \"$(systemctl show -P ActiveState {HU_SERVICE})\" = inactive", timeout=60)
    done = int(now())
    after = hu_state()
    print(f"   after the catch-up: {after}")
    print(machine.succeed(f"cat {HARNESS_UPDATE_LOG}; journalctl --no-pager -o short-precise -u {HU_SERVICE} -u {HU_TIMER} --since @{started - 2}"))
    check(system_show(HU_TIMER, "ActiveState") == "active", "9: the released timer is active")
    check(system_show(HU_SERVICE, "TriggeredBy") == HU_TIMER, "9: the run was triggered by the timer, not by a hand")
    check(system_show(HU_SERVICE, "ActiveState") == "inactive" and system_show(HU_SERVICE, "Result") == "success",
          "9: the catch-up's service reached its terminal (inactive, Result=success)")
    check(system_show(HU_SERVICE, "ExecMainStatus") == "0", "9: the catch-up's service exited 0")
    check(done < boundary, f"9: the catch-up finished at {done}, before the next regular elapse at {boundary}")
    check(after["lines"] == before["lines"] + 1, f"9: the log gained exactly one line ({before['lines']} -> {after['lines']})")
    check(after["last"] != before["last"], f"9: LastTriggerUSec moved ({before['last']!r} -> {after['last']!r})")
    check(after["stamp_epoch"] >= started - 1 and after["stamp_epoch"] < boundary, "9: the stamp was touched by the catch-up")
    new_line = machine.succeed(f"tail -n 1 {HARNESS_UPDATE_LOG}").strip()
    check(started - 2 <= int(new_line.split(" ")[0]) < boundary, f"9: the new line is the catch-up's ({new_line})")
    # Exactly one before the regular elapse; the regular elapse then adds the next.
    machine.succeed(f"while [ $(date +%s) -lt {boundary - 2} ]; do sleep 1; done", timeout=200)
    check(lines_of(HARNESS_UPDATE_LOG) == before["lines"] + 1, "9: still exactly one run just before the next regular elapse")
    next_elapse = system_show(HU_TIMER, "NextElapseUSecRealtime")
    print(f"   NextElapseUSecRealtime: {next_elapse}")
    machine.wait_until_succeeds(f"test $(wc -l < {HARNESS_UPDATE_LOG}) -eq {before['lines'] + 2}", timeout=60)
    check(True, "9: the regular elapse ran once more afterwards")
    machine.succeed(f"systemctl stop {HU_TIMER}")

# ------------------------------------------------------------------ the tally
print(f"-- switch-to-configuration exit codes: {SWITCH_CODES}")
print(f"CHECKS: {COUNTS['total']} total, {COUNTS['total'] - len(FAILURES)} passed, {len(FAILURES)} failed")
for failure in FAILURES:
    print(f"FAILED: {failure}")
assert not FAILURES, f"{len(FAILURES)} check(s) failed"
print("ALL STEPS PASSED")
