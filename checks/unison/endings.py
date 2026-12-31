"""The service's own start command: which endings only a person can mend."""
import json
import os
import pathlib
import signal
import socket
import subprocess
import sys
import time

command, unison = sys.argv[1:]
runner, _ = command.split()

PASSPHRASE_REFUSED, FATAL = 77, 3
REFUSED = 'sign_and_send_pubkey: signing failed for ED25519 "(none)" from agent: agent refused operation'
DENIED = "example@replica.cluster.example: Permission denied (publickey)."
LOCKED = "Error: Warning: the archives are locked.  "
CONNECTED = "Connected [//master//home/example/code -> //replica//home/example/code]"

# The runner's own words around a program that says what Unison or ssh would.
script = next(line for line in pathlib.Path(runner).read_text().splitlines() if line.startswith("exec ")).split()
*python_and_runner, declared = script[1:script.index(unison)]

# What the key agent said is in the journal, which is not here: a file says it.
agent_said = pathlib.Path(os.environ["HOME"]) / "agent-said"
agent_asked_since = agent_said.with_name("agent-asked-since")
cfg = json.loads(pathlib.Path(declared).read_text())
assert cfg["notificationCommand"][0].endswith("/bin/notify-send"), cfg
assert "--expire-time=0" in cfg["notificationCommand"], cfg
notices = agent_said.with_name("notices")
cfg["notificationCommand"] = ["sh", "-c", f'printf "%s\\n" "$0" >> {notices}']
for ending in cfg["endings"]:
    if ending["question"]:
        assert "--since=@{since}" in ending["question"]["heard"], ending
        ending["question"]["heard"] = ["sh", "-c", f'echo "$0" >> {agent_asked_since}; cat {agent_said}', "{since}"]
heard_from_a_file = agent_said.with_name("endings.json")
heard_from_a_file.write_text(json.dumps(cfg))
python_and_endings = [*python_and_runner, str(heard_from_a_file)]
CLOSED = "ssh sign request failed: Operation cancelled <Pinentry>"
WRONG = "ssh sign request failed: Bad passphrase <GPG Agent>"
UNANSWERED = "ssh sign request failed: Timeout <Pinentry>"
NO_WINDOW = "ssh sign request failed: Inappropriate ioctl for device <Pinentry>"


def in_the_journal(*lines, apart=30):
    """As journalctl prints them, the last said now."""
    first = time.time() - apart * (len(lines) - 1)
    return "".join(
        json.dumps({"__REALTIME_TIMESTAMP": str(int((first + apart * number) * 1e6)), "MESSAGE": line}) + "\n"
        for number, line in enumerate(lines)
    )


agent_said.write_text(in_the_journal(UNANSWERED, "starting a new PIN Entry", CLOSED))


def ending_of(program):
    return subprocess.run(
        python_and_endings + ["sh", "-c", program],
        stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=20,
    )


def says(*lines, status=FATAL):
    text = "".join(line + "\\r\\n" for line in lines)
    return f"printf '{text}' >&2; exit {status}"


for name, program, status in [
    ("refused passphrase", says(REFUSED, DENIED, "Error: Lost connection with the server"), PASSPHRASE_REFUSED),
    ("refused after the replica stopped waiting", says(REFUSED, "Connection closed by 192.0.2.1 port 22"), PASSPHRASE_REFUSED),
    ("replica without its accounts", says(DENIED, "Error: Lost connection with the server"), FATAL),
    ("another key accepted, then a lost link", says(REFUSED, CONNECTED, "Error: Lost connection with the server"), FATAL),
    ("a second Unison in the middle of the work", says("Reconciling changes", "Propagating updates", LOCKED), FATAL),
    ("asked to stop well", says(REFUSED, status=0), 0),
    ("a file named like a failure", says("  skipped: Error: Internal error: On-disk archives are not identical.", status=1), 1),
]:
    notices.unlink(missing_ok=True)
    result = ending_of(program)
    assert result.returncode == status, (name, result)
    last = result.stdout.decode().splitlines()[-1]
    assert last.startswith("<3>Stopped: ") == (status == PASSPHRASE_REFUSED), (name, last)
    assert "{" not in last or status != PASSPHRASE_REFUSED, last
    if status == PASSPHRASE_REFUSED:
        assert notices.read_text().splitlines() == [last.removeprefix("<3>")], name
    else:
        assert not notices.exists(), name
print("endings: a refused passphrase is told from an outage and an accepted key")

agent_said.write_text(in_the_journal(WRONG))
assert ending_of(says(REFUSED, DENIED)).returncode == PASSPHRASE_REFUSED

# The journal is written a moment after the agent has spoken. What another
# program was told stands there before, or comes a moment later.
for before, after in [((), ()), ((UNANSWERED,), ()), ((), (UNANSWERED,)), ((UNANSWERED,), (UNANSWERED,))]:
    agent_said.write_text(in_the_journal(*before, "starting a new PIN Entry", apart=0.8))
    service = subprocess.Popen(python_and_endings + ["sh", "-c", says(REFUSED, DENIED)], stdout=subprocess.PIPE, text=True)
    assert any(line.startswith(REFUSED) for line in service.stdout)
    for said in [(CLOSED,), after]:
        time.sleep(0.3)
        with agent_said.open("a") as journal:
            journal.write(in_the_journal(*said))
    assert service.wait(timeout=20) == PASSPHRASE_REFUSED, (before, after)
print("endings: a refusal is heard though the journal shows it a moment later, and others are asked too")


class Waiting:
    """The service, asked for the passphrase: the first runs are refused it by
    the agent, the later ones reach the replica and stay with it."""

    def __init__(self, *agent, unanswered=1, asking=""):
        agent_said.write_text(in_the_journal(*agent))
        agent_asked_since.unlink(missing_ok=True)
        notices.unlink(missing_ok=True)
        self.runs = agent_said.with_name("runs")
        self.runs.write_text("")
        address = agent_said.with_name("systemd")
        address.unlink(missing_ok=True)
        self.systemd = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM)
        self.systemd.bind(str(address))
        self.systemd.settimeout(10)
        program = f"""
            test -z "$NOTIFY_SOCKET" || exit 9
            echo >> {self.runs}
            if test $(wc -l < {self.runs}) -gt {unanswered}; then echo reached; exec sleep 60; fi
            echo asked; {asking}
            {says(REFUSED, DENIED)}
        """
        self.service = subprocess.Popen(
            python_and_endings + ["sh", "-c", program],
            stdout=subprocess.PIPE, env=os.environ | {"NOTIFY_SOCKET": str(address)}, text=True,
        )
        self.told("READY=1")

    def told(self, state):
        said = self.systemd.recv(65536).decode()
        assert said.startswith(state), (state, said)

    def says(self, start):
        for line in self.service.stdout:
            if line.startswith(start):
                return
        raise AssertionError(start)

    def is_back(self):
        self.service.send_signal(signal.SIGUSR1)

    def ran(self):
        return len(self.runs.read_text().splitlines())

    def stop(self):
        self.service.terminate()
        assert self.service.wait(timeout=10) == -signal.SIGTERM


for agent in [(UNANSWERED,), (CLOSED, UNANSWERED), (NO_WINDOW,), ()]:
    began = time.time()
    waiting = Waiting(*agent)
    waiting.says("<5>Waiting: ")
    waiting.told("STATUS=Waiting: ")
    assert len(notices.read_text().splitlines()) == 1
    assert abs(float(agent_asked_since.read_text().split()[0]) - began) < 5
    time.sleep(1)
    assert waiting.service.poll() is None and waiting.ran() == 1, agent
    waiting.is_back()
    waiting.told("STATUS=")
    waiting.says("reached")
    # He is back again, and nothing waits for him.
    waiting.is_back()
    time.sleep(1)
    assert waiting.ran() == 2
    waiting.stop()
waiting = Waiting(UNANSWERED)
waiting.says("<5>Waiting: ")
waiting.stop()
assert waiting.ran() == 1
print("endings: an unanswered question waits for him, and is asked again once when he is back")

# It cannot be put to him: away, that is not known to matter; back, it is.
waiting = Waiting(NO_WINDOW, unanswered=2)
waiting.says("<5>Waiting: ")
waiting.is_back()
waiting.says("<3>Stopped: ")
assert waiting.service.wait(timeout=10) == PASSPHRASE_REFUSED
assert waiting.ran() == 2
print("endings: a question that cannot be put to him ends the service once he is back")

# He comes back while the window that nobody answered still stands.
waiting = Waiting(UNANSWERED, unanswered=2, asking="sleep 2;")
waiting.says("asked")
waiting.is_back()
waiting.says("asked")
waiting.told("STATUS=Waiting: ")
assert waiting.ran() == 2
waiting.is_back()
waiting.told("STATUS=")
waiting.says("reached")
waiting.stop()
assert len(notices.read_text().splitlines()) == 1
waiting = Waiting(UNANSWERED, unanswered=2)
waiting.told("STATUS=Waiting: ")
waiting.is_back()
waiting.told("STATUS=")
waiting.told("STATUS=Waiting: ")
assert waiting.ran() == 2
assert len(notices.read_text().splitlines()) == 1, notices.read_text()
waiting.stop()
print("a second missed window in the same uninterrupted failure sends no second desktop notice")
print("endings: a return while he is being asked has a question of its own")

result = ending_of("printf 'one\\n'; printf 'two\\r\\n' >&2; printf '\\377no end'")
assert (result.returncode, result.stdout) == (0, b"one\ntwo\r\n\xffno end"), result
# An ssh that lives on with the pipe must not hold the end back.
started = time.monotonic()
result = subprocess.Popen(python_and_endings + ["sh", "-c", "sleep 15 & echo ended; exit 3"], stdout=subprocess.DEVNULL)
assert result.wait(timeout=10) == 3 and time.monotonic() - started < 10
running = subprocess.Popen(python_and_endings + ["sh", "-c", "echo up; exec sleep 60"], stdout=subprocess.PIPE)
assert running.stdout.readline() == b"up\n"
running.terminate()
assert running.wait(timeout=10) == -signal.SIGTERM
assert running.stdout.read() == b""
print("endings: what is said passes unchanged, a lingering child is not waited for, a stop ends the program")
