{ pkgs, ... }:

pkgs.runCommand "context-skills-singleton-layout" {
  nativeBuildInputs = [ pkgs.babashka pkgs.coreutils pkgs.diffutils pkgs.gnugrep ];
} ''
  set -eu
  generator=${../../packages/context-skills/generate.clj}

  valid="$TMPDIR/valid"
  mkdir -p "$valid/vision/nexus" "$valid/inquiry/question" "$valid/role"
  cat > "$valid/vision/nexus/0.md" <<'MODULE'
---
description: First Nexus account
visibility: skill
---
zero body
MODULE
  cat > "$valid/vision/nexus/1.md" <<'MODULE'
---
description: Current Nexus account
visibility: start
---
one body
MODULE
  printf '%s\n' --- 'visibility: skill' --- 'span body' > "$valid/vision/nexus/0-1.md"
  printf '%s\n' 'all body' > "$valid/vision/nexus/all.md"
  printf '%s\n' 'question body' > "$valid/inquiry/question/12.md"
  mkdir -p "$valid/role/book-reader-procedure" "$valid/state/hosts" "$valid/intent/never"
  printf '%s\n' --- 'visibility: skill' --- 'procedure body' > "$valid/role/book-reader-procedure/0.md"
  printf '%s\n' --- 'visibility: skill' --- 'hosts body' > "$valid/state/hosts/0.md"
  printf '%s\n' --- 'visibility: skill' --- 'intent body' > "$valid/intent/never/0.md"

  bb "$generator" "$TMPDIR/out" "$valid=revision-one"
  cat > "$TMPDIR/expected-modules" <<'EXPECTED'
role:book-reader-procedure:0 revision-one role/book-reader-procedure/0.md
state:hosts:0 revision-one state/hosts/0.md
vision:nexus:0 revision-one vision/nexus/0.md
vision:nexus:0-1 revision-one vision/nexus/0-1.md
EXPECTED
  diff -u "$TMPDIR/expected-modules" "$TMPDIR/out/modules"
  grep -F 'description: First Nexus account' "$TMPDIR/out/.claude/skills/vision:nexus:0/SKILL.md"
  grep -F 'zero body' "$TMPDIR/out/.claude/skills/vision:nexus:0/SKILL.md"
  test ! -e "$TMPDIR/out/.agents/skills/vision:nexus:1"
  test ! -e "$TMPDIR/out/.agents/skills/intent:never:0"
  test ! -e "$TMPDIR/out/.codex/skills"
  grep -F 'hosts body' "$TMPDIR/out/.opencode/skills/state:hosts:0/SKILL.md"
  grep -F 'procedure body' "$TMPDIR/out/.pi/skills/role:book-reader-procedure:0/SKILL.md"

  expect_failure() {
    name="$1"
    root="$2"
    expected="$3"
    if bb "$generator" "$TMPDIR/out-$name" "$root=revision-$name" >"$TMPDIR/$name.out" 2>"$TMPDIR/$name.err"; then
      echo "expected $name fixture to fail" >&2
      exit 1
    fi
    grep -F "$expected" "$TMPDIR/$name.err"
  }

  wrong_kind_flat="$TMPDIR/wrong-kind-flat"
  mkdir -p "$wrong_kind_flat/vision"
  printf '%s\n' flat > "$wrong_kind_flat/vision/nexus.md"
  expect_failure wrong-kind-flat "$wrong_kind_flat" 'not a module topic directory:'

  bad_topic="$TMPDIR/bad-topic"
  mkdir -p "$bad_topic/vision/Bad_Topic"
  printf '%s\n' bad > "$bad_topic/vision/Bad_Topic/0.md"
  expect_failure bad-topic "$bad_topic" 'invalid topic:'

  leading_zero="$TMPDIR/leading-zero"
  mkdir -p "$leading_zero/vision/nexus"
  printf '%s\n' bad > "$leading_zero/vision/nexus/01.md"
  expect_failure leading-zero "$leading_zero" 'invalid version:'

  span_equal="$TMPDIR/span-equal"
  mkdir -p "$span_equal/vision/nexus"
  printf '%s\n' bad > "$span_equal/vision/nexus/1-1.md"
  expect_failure span-equal "$span_equal" 'invalid version:'

  span_reversed="$TMPDIR/span-reversed"
  mkdir -p "$span_reversed/vision/nexus"
  printf '%s\n' bad > "$span_reversed/vision/nexus/2-1.md"
  expect_failure span-reversed "$span_reversed" 'invalid version:'

  span_leading_zero="$TMPDIR/span-leading-zero"
  mkdir -p "$span_leading_zero/vision/nexus"
  printf '%s\n' bad > "$span_leading_zero/vision/nexus/01-2.md"
  expect_failure span-leading-zero "$span_leading_zero" 'invalid version:'

  span_three_parts="$TMPDIR/span-three-parts"
  mkdir -p "$span_three_parts/vision/nexus"
  printf '%s\n' bad > "$span_three_parts/vision/nexus/0-1-2.md"
  expect_failure span-three-parts "$span_three_parts" 'invalid version:'

  span_nonnumeric="$TMPDIR/span-nonnumeric"
  mkdir -p "$span_nonnumeric/vision/nexus"
  printf '%s\n' bad > "$span_nonnumeric/vision/nexus/a-b.md"
  expect_failure span-nonnumeric "$span_nonnumeric" 'invalid version:'

  all_capitalised="$TMPDIR/all-capitalised"
  mkdir -p "$all_capitalised/vision/nexus"
  printf '%s\n' bad > "$all_capitalised/vision/nexus/All.md"
  expect_failure all-capitalised "$all_capitalised" 'invalid version:'

  nested="$TMPDIR/nested"
  mkdir -p "$nested/vision/nexus/deeper"
  expect_failure nested "$nested" 'not a module source:'

  symlinked="$TMPDIR/symlinked"
  mkdir -p "$symlinked/vision/nexus" "$symlinked/source"
  printf '%s\n' linked > "$symlinked/source/0.md"
  ln -s "$symlinked/source/0.md" "$symlinked/vision/nexus/0.md"
  expect_failure symlinked "$symlinked" 'not a module source:'

  bad_visibility="$TMPDIR/bad-visibility"
  mkdir -p "$bad_visibility/knowledge/invalid"
  printf '%s\n' --- 'visibility: skill' 'visibility: start' --- body > "$bad_visibility/knowledge/invalid/0.md"
  expect_failure bad-visibility "$bad_visibility" 'invalid visibility in knowledge:invalid:0:'

  duplicate="$TMPDIR/duplicate"
  mkdir -p "$duplicate/vision/nexus"
  printf '%s\n' duplicate > "$duplicate/vision/nexus/0.md"
  if bb "$generator" "$TMPDIR/out-duplicate" "$valid=revision-one" "$duplicate=revision-two" \
      >"$TMPDIR/duplicate.out" 2>"$TMPDIR/duplicate.err"; then
    echo 'expected duplicate identity fixture to fail' >&2
    exit 1
  fi
  grep -F 'duplicate module ids: vision:nexus:0' "$TMPDIR/duplicate.err"

  # Preserve rejection of duplicate legacy flat role identities too.
  printf '%s\n' 'procedure body' > "$valid/role/book-reader-procedure.md"
  duplicate_role="$TMPDIR/duplicate-role"
  mkdir -p "$duplicate_role/role"
  printf '%s\n' duplicate > "$duplicate_role/role/book-reader-procedure.md"
  if bb "$generator" "$TMPDIR/out-duplicate-role" "$valid=revision-one" "$duplicate_role=revision-two" \
      >"$TMPDIR/duplicate-role.out" 2>"$TMPDIR/duplicate-role.err"; then
    echo 'expected duplicate flat role identity fixture to fail' >&2
    exit 1
  fi
  grep -F 'duplicate module ids: role:book-reader-procedure' "$TMPDIR/duplicate-role.err"

  touch "$out"
''
