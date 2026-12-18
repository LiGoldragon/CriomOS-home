"""Local real-Unison fixtures; no SSH, credential, or live user tree access."""
import ctypes
import json
import os
import pathlib
import select
import subprocess
import sys
import tempfile
import time

unison, profile_path, ssh = sys.argv[1:]
generated_profile = pathlib.Path(profile_path).read_text()
profiles = pathlib.Path(os.environ["HOME"]) / ".unison"
profiles.mkdir(exist_ok=True)


def with_fixture_roots(master, replica):
    return generated_profile.replace(
        "ssh://example@replica.cluster.example//home/example/code", str(replica)
    ).replace("/home/example/code", str(master))


# Preserve the generated remote-root syntax and its deletion scope. Instead
# of authenticating or opening a network connection, start the real Unison
# server locally over the file descriptors normally provided by ssh.
with tempfile.TemporaryDirectory() as temporary:
    root = pathlib.Path(temporary)
    master, replica = root / "master", root / "replica"
    master.mkdir()
    replica.mkdir()
    fake = root / "unison-ssh"
    fake.write_text(
        "#!" + sys.executable + "\n"
        "import os, sys\n"
        f"os.execv({unison!r}, [{unison!r}, *sys.argv[sys.argv.index('-server'):]])\n"
    )
    fake.chmod(0o700)
    replica_uri = f"ssh://example@replica.cluster.example/{replica}"
    profile = with_fixture_roots(master, replica_uri)
    profile = profile.replace("repeat = watch\n", "")
    profile = profile.replace("sshcmd = " + ssh, "sshcmd = " + str(fake))
    (profiles / "batch-fixture.prf").write_text(profile)

    (master / "file").write_text("initial master\n")
    (master / "ordinary").write_text("ordinary removal should travel\n")
    (master / ".git").mkdir()
    (master / ".git" / "fixture").write_text("version control is carried\n")
    (master / "link").symlink_to("file")
    (master / "checks").mkdir()
    source = pathlib.Path("checks/target-store-realization.nix")
    (master / source).write_text("source from master\n")
    private_builds = [
        (master, replica, pathlib.Path("target")),
        (master, replica, pathlib.Path("member/target-master")),
        (replica, master, pathlib.Path("target-replica")),
        (replica, master, pathlib.Path("other/target")),
    ]
    for owner, _, directory in private_builds:
        (owner / directory).mkdir(parents=True)
        (owner / directory / "build").write_text("private build\n")

    def synchronize(expected=0):
        result = subprocess.run(
            [unison, "batch-fixture"], stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT, timeout=30, text=True,
        )
        assert result.returncode == expected, result.stdout
        return result.stdout

    synchronize()
    assert (replica / "file").read_text() == "initial master\n"
    assert (replica / ".git" / "fixture").is_file()
    assert (replica / "link").is_symlink()
    assert (replica / source).read_text() == "source from master\n"
    for _, peer, directory in private_builds:
        assert (peer / directory).is_dir(), directory
        assert not (peer / directory / "build").exists(), directory
    (replica / "from-replica").write_text("replica writes travel back\n")
    (replica / source).write_text("source edited by replica\n")
    synchronize()
    assert (master / "from-replica").read_text() == "replica writes travel back\n"
    assert (master / source).read_text() == "source edited by replica\n"
    (master / "file").write_text("master conflict winner\n")
    (replica / "file").write_text("replica competing contents with different size\n")
    synchronize()
    assert (replica / "file").read_text() == "master conflict winner\n"
    for _, peer, directory in private_builds:
        (peer / directory).rmdir()
    (master / source).unlink()
    (replica / "ordinary").unlink()
    refused = synchronize(expected=1)
    reason = "would delete a file with nodeletion or nodeletionpartial set"
    for protected in [source, *(directory for _, _, directory in private_builds)]:
        assert f"skipped: {protected} ({reason})" in refused, refused
    for owner, peer, directory in private_builds:
        assert (owner / directory / "build").read_text() == "private build\n", refused
        assert not (peer / directory).exists(), refused
    assert (replica / source).read_text() == "source edited by replica\n", refused
    assert not (master / source).exists(), refused
    assert not (master / "ordinary").exists(), refused
    print("generated profile: source create/update, private builds on either root, protected and ordinary deletions passed")

# Run the deployed profile with local roots, preserving its watch and ignore
# settings. Kernel filesystem events drive the fixture; deadlines only fail it.
with tempfile.TemporaryDirectory() as temporary:
    root = pathlib.Path(temporary)
    master, replica = root / "master", root / "replica"
    master.mkdir()
    replica.mkdir()
    (master / "result").symlink_to("/nix/store/fixture-default")
    (master / "result-bin").symlink_to("/nix/store/fixture-bin")
    (master / "result-dev").symlink_to("/nix/store/fixture-dev")
    (master / "resultnotes").write_text("ordinary content stays\n")
    profile = with_fixture_roots(master, replica)
    (profiles / "watch-fixture.prf").write_text(profile)
    libc = ctypes.CDLL(None, use_errno=True)
    descriptor = libc.inotify_init1(os.O_CLOEXEC | os.O_NONBLOCK)
    assert descriptor >= 0
    for directory in [master, replica]:
        assert libc.inotify_add_watch(descriptor, os.fsencode(directory), 0x00000388) >= 0
    def await_contents(path, contents):
        deadline = time.monotonic() + 30
        while True:
            if path.is_file() and path.read_text() == contents:
                return
            remaining = deadline - time.monotonic()
            assert remaining > 0, ("watch propagation deadline", str(path))
            assert select.select([descriptor], [], [], remaining)[0], ("no filesystem event", str(path))
            os.read(descriptor, 65536)
    with (root / "watch.log").open("wb") as log:
        process = subprocess.Popen([unison, "watch-fixture"], stdout=log, stderr=subprocess.STDOUT)
        try:
            await_contents(replica / "resultnotes", "ordinary content stays\n")
            (master / "from-master").write_text("watch master update\n")
            await_contents(replica / "from-master", "watch master update\n")
            (replica / "from-replica").write_text("watch replica update\n")
            await_contents(master / "from-replica", "watch replica update\n")
            for name in ["result", "result-bin", "result-dev"]:
                assert not (replica / name).is_symlink(), name
            assert process.poll() is None
            print("profile watch: event-driven bidirectional updates, result/output links excluded, resultnotes retained")
        except BaseException:
            log.flush()
            print((root / "watch.log").read_text(errors="replace"))
            raise
        finally:
            process.terminate()
            try:
                process.wait(timeout=10)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait(timeout=10)
            os.close(descriptor)

# Exercise Unison's own sshargs parsing, using a fixture program that cannot
# open a network connection. No production daemon or user directory is used.
with tempfile.TemporaryDirectory() as temporary:
    root = pathlib.Path(temporary)
    agent = root / "agent.sock"
    captured = root / "arguments.json"
    fake = root / "ssh"
    fake.write_text("#!" + sys.executable + "\nimport json,os,pathlib,sys\npathlib.Path(os.environ['UNISON_FIXTURE_ARGUMENTS']).write_text(json.dumps(sys.argv[1:]))\nsys.exit(1)\n")
    fake.chmod(0o700)
    profile = generated_profile.replace("sshcmd = " + ssh, "sshcmd = " + str(fake))
    profile = profile.replace("/home/example/code", str(root / "tree"))
    (root / "tree").mkdir()
    (profiles / "closed-ssh.prf").write_text(profile)
    environment = dict(os.environ, SSH_AUTH_SOCK=str(agent), UNISON_FIXTURE_ARGUMENTS=str(captured))
    failed = subprocess.run([unison, "closed-ssh"], env=environment, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=30)
    assert failed.returncode != 0
    arguments = json.loads(captured.read_text())
    for argument in ["-F", "none", "-oBatchMode=yes", "-oIdentityAgent=SSH_AUTH_SOCK", "-oIdentityFile=none", "-oUserKnownHostsFile=none", "-oGlobalKnownHostsFile=/etc/ssh/ssh_known_hosts", "-oStrictHostKeyChecking=yes", "-oPreferredAuthentications=publickey"]:
        assert argument in arguments, arguments
    # -G resolves options without authenticating or opening a connection.
    server_program = next(line.removeprefix("servercmd = ") for line in profile.splitlines() if line.startswith("servercmd = "))
    options = arguments[:arguments.index(server_program)]
    if "-l" in options:
        # Unison supplies the declared user explicitly; retain it for -G.
        assert options[options.index("-l") + 1] == "example"
    effective = subprocess.run([ssh, "-G"] + options, env=environment, check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=30).stdout.decode()
    for setting in ["batchmode yes", "identityfile none", "userknownhostsfile none", "globalknownhostsfile /etc/ssh/ssh_known_hosts", "stricthostkeychecking true", "preferredauthentications publickey"]:
        assert setting in effective, (setting, effective)
    print("closed SSH: exact Unison argument delivery and non-network OpenSSH effective configuration passed")
