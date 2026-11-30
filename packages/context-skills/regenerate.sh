# Run the same receipt-checked writer as the source cutover. An explicit
# config is required to adopt existing output; the default owns only what it
# publishes itself and refuses collisions on adoption.
primary="${PRIMARY:-$HOME/primary}"
reconciler="${RECONCILER:?RECONCILER is the path of reconcile-skills.py}"
generator="${GENERATOR:?GENERATOR is the path of generate.clj}"
if [ -n "${CONTEXT_SKILLS_CONFIG:-}" ]; then
  exec python3 "$reconciler" "$CONTEXT_SKILLS_CONFIG" "$@"
fi

state="${XDG_STATE_HOME:-$HOME/.local/state}/context-skills"
lock="${XDG_RUNTIME_DIR:?}/context-skills.lock"
umask 077
mkdir -p "$state"
touch "$lock"
exec 9>"$lock"
flock 9
if [ ! -e "$state/owned.json" ]; then
  printf '{}\n' > "$state/owned.json"
fi
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
python3 - "$work/config.json" "$primary" "$state" "$lock" "$generator" <<'PY'
import json, pathlib, shutil, sys
path, workspace, state, lock, generator = sys.argv[1:]
config = dict(
    babashka=shutil.which("bb"),
    generator=generator,
    git=shutil.which("git"),
    lock=lock,
    output=workspace,
    ownership=str(pathlib.Path(state) / "owned.json"),
    surfaces=[".claude/skills", ".agents/skills", ".pi/skills", ".opencode/skills"],
    sources=[
        dict(name=name, ref="refs/heads/main",
             repository=str(pathlib.Path(workspace) / "repos" / name))
        for name in ("psyche-belief", "mind-belief", "field-belief")
    ],
)
pathlib.Path(path).write_text(json.dumps(config))
PY
flock -u 9
exec 9>&-
python3 "$reconciler" "$work/config.json" "$@"
