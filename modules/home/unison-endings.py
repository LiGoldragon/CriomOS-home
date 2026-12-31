"""Run Unison, pass on what it says, and give named endings their own status.

Usage: unison-endings.py ENDINGS.json UNISON [ARGUMENT...]

Unison and its ssh end with the same status whether the replica is away or a
person is needed. An ending in ENDINGS.json is recognized by a whole line that
was said, and not taken back by a later one, before Unison ended by its own
failure. Its plain text is then said last, and its status given to systemd.
An ending that may also pass by itself is one only when Unison, started again,
ends so as often in a row as its tries say.
Everything else ends as Unison ended.

An ending may be a question to him that Unison cannot tell the answer of. Who
asked him is then heard: only where he refused does it end. Where he did not
answer, he is away: the service lives on without Unison, says that it waits,
and runs Unison again when SIGUSR1 says that he is back. Where it still cannot
be put to him then, that is for a person to mend, and it ends too.
"""
import json
import os
import re
import select
import signal
import socket
import subprocess
import sys
import time

LONGEST_LINE = 65536


class Question:
    def __init__(self, declared):
        self.heard = declared["heard"]
        self.ended = re.compile(declared["ended"])
        self.refused = re.compile(declared["refused"])
        self.unasked = re.compile(declared["unasked"])
        self.text = declared["text"]

    def ends(self, said_at, he_is_back, hearing_delays):
        """He refused it, or he is back and it cannot be put to him. Others are
        asked for too: this one ended nearest to when ssh said so. Where nothing
        tells, it counts as unanswered: he is asked once more, nothing is lost."""
        command = [part.replace("{since}", f"{said_at - 1:.6f}") for part in self.heard]
        for pause in hearing_delays:
            time.sleep(pause)
            heard = subprocess.run(command, stdout=subprocess.PIPE, text=True, errors="replace").stdout
            ended = [
                (abs(int(line["__REALTIME_TIMESTAMP"]) / 1e6 - said_at), line["MESSAGE"])
                for line in map(json.loads, heard.splitlines())
                if isinstance(line.get("MESSAGE"), str) and self.ended.fullmatch(line["MESSAGE"])
            ]
            if ended:
                _, how = min(ended)
                return bool(self.refused.fullmatch(how) or he_is_back and self.unasked.fullmatch(how))
        return False


class Ending:
    def __init__(self, declared):
        self.status = declared["exitStatus"]
        self.text = declared["text"]
        self.tries = declared["tries"]
        self.pause = declared["pauseSeconds"]
        self.said = re.compile(declared["said"])
        self.taken_back = re.compile(declared["takenBack"]) if declared["takenBack"] else None
        self.not_after = re.compile(declared["notAfter"]) if declared["notAfter"] else None
        self.counts = True
        self.question = Question(declared["question"]) if declared["question"] else None
        self.holds = False
        self.said_at = None

    def hear(self, line):
        if self.not_after and self.not_after.fullmatch(line):
            self.counts = False
        if self.counts and self.said.fullmatch(line):
            self.holds = True
            self.said_at = time.time()
        elif self.taken_back and self.taken_back.fullmatch(line):
            self.holds = False


class Listener:
    """Hears whole lines; a carriage return starts one, as on a terminal."""

    def __init__(self, endings):
        self.endings = endings
        self.rest = b""

    def feed(self, data):
        *lines, rest = re.split(rb"[\r\n]", self.rest + data)
        self.rest = rest[:LONGEST_LINE]
        for line in lines:
            self.hear(line)

    def finish(self):
        self.hear(self.rest)
        return next((ending for ending in self.endings if ending.holds), None)

    def hear(self, line):
        text = line.decode("utf-8", "replace")
        for ending in self.endings:
            ending.hear(text)


def pass_on(source, child, listener):
    """Until Unison has ended and all it said is passed on. An ssh that lives
    on with the other end of the pipe is not waited for."""
    ended = os.pidfd_open(child.pid)
    waiting = select.poll()
    waiting.register(source, select.POLLIN)
    waiting.register(ended, select.POLLIN)
    while True:
        ready = [descriptor for descriptor, _ in waiting.poll()]
        if source not in ready:
            break
        data = os.read(source, 65536)
        if not data:
            waiting.unregister(source)
            continue
        listener.feed(data)
        sys.stdout.buffer.write(data)
        sys.stdout.buffer.flush()
    os.close(ended)


def end_by(signum):
    signal.signal(signum, signal.SIG_DFL)
    signal.pthread_sigmask(signal.SIG_UNBLOCK, {signum})
    os.kill(os.getpid(), signum)


def tell_systemd(address, *states):
    if address:
        with socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM) as systemd:
            systemd.connect("\0" + address[1:] if address.startswith("@") else address)
            systemd.send("\n".join(states).encode())


class Service:
    """Unison under systemd: started, stopped and told of his return."""

    def __init__(self, command):
        self.command = command
        self.child = None
        self.stopped = None
        self.returned = False
        self.address = os.environ.pop("NOTIFY_SOCKET", None)
        signal.signal(signal.SIGTERM, self.stop)
        signal.signal(signal.SIGUSR1, self.see_him)
        tell_systemd(self.address, "READY=1")

    def stop(self, signum, _frame):
        if not self.child:
            end_by(signum)
        self.stopped = signum
        self.child.send_signal(signum)

    def see_him(self, _signum, _frame):
        self.returned = True

    def run(self, endings):
        """Unison once: its status, and the ending it met. A stop ends the program."""
        self.returned = False
        listener = Listener(endings)
        self.child = subprocess.Popen(self.command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        pass_on(self.child.stdout.fileno(), self.child, listener)
        status = self.child.wait()
        self.child = None
        ending = listener.finish()
        if self.stopped:
            end_by(self.stopped)
        if status < 0:
            end_by(-status)
        return status, ending

    def wait_for_him(self, text):
        """Not where he came back while the question stood: it was put before he
        came, and he is asked once at each return."""
        signals = {signal.SIGTERM, signal.SIGUSR1}
        signal.pthread_sigmask(signal.SIG_BLOCK, signals)
        if not self.returned:
            tell_systemd(self.address, "STATUS=" + text)
            if signal.sigwait(signals) == signal.SIGTERM:
                end_by(signal.SIGTERM)
            tell_systemd(self.address, "STATUS=")
        signal.pthread_sigmask(signal.SIG_UNBLOCK, signals)


def notice(cfg, priority, message):
    print(f"\n<{priority}>" + message, flush=True)
    if cfg["notificationCommand"]:
        try:
            subprocess.run(
                [*cfg["notificationCommand"], message], timeout=cfg["notificationTimeout"],
                check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            )
        except (OSError, subprocess.SubprocessError):
            # A desktop that cannot display the notice still has the journal
            # and unit status. Do not retry the notification.
            pass


def main():
    declared, *command = sys.argv[1:]
    with open(declared, encoding="utf-8") as file:
        cfg = json.load(file)
    service = Service(command)
    tried = 0
    he_is_back = False
    missed_notice_shown = False
    while True:
        status, ending = service.run([Ending(each) for each in cfg["endings"]])
        if status == 0 or not ending:
            return status
        if ending.question and not ending.question.ends(ending.said_at, he_is_back, cfg["hearingDelays"]):
            if not missed_notice_shown:
                notice(cfg, 5, ending.question.text)
                missed_notice_shown = True
            service.wait_for_him(ending.question.text)
            he_is_back = True
            tried = 0
            continue
        tried += 1
        if tried >= ending.tries:
            notice(cfg, 3, ending.text)
            return ending.status
        time.sleep(ending.pause)


if __name__ == "__main__":
    sys.exit(main())
