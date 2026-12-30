{ pkgs, ... }:

pkgs.runCommand "context-skills-singleton-layout" {
  nativeBuildInputs = [ pkgs.babashka pkgs.coreutils pkgs.diffutils pkgs.gnugrep pkgs.gnused ];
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
  mkdir -p "$valid/knowledge/nested"
  printf '%s\n' --- 'visibility: skill' --- 'nested full body' > "$valid/knowledge/nested/2.4.6.md"
  printf '%s\n' --- 'visibility: skill' --- 'rooted full body' > "$valid/knowledge:rooted:3.0.1.md"
  printf '%s\n' --- 'visibility: skill' --- 'flat full body' > "$valid/knowledge/method_1.2.3.md"
  printf '%s\n' --- 'visibility: skill' --- 'flat span body' > "$valid/knowledge/method_0-1.md"
  printf '%s\n' --- 'visibility: skill' --- 'flat all body' > "$valid/knowledge/method_all.md"
  printf '%s\n' --- 'visibility: legacy-harness' --- 'legacy harness body' > "$valid/knowledge/compat_1.0.0.md"
  printf '%s\n' --- 'visibility: legacy-harness' --- 'ineligible legacy harness body' > "$valid/intent/compat_1.0.0.md"
  printf '%s\n' --- 'visibility: start' --- 'hidden flat body' > "$valid/knowledge/start_1.2.3.md"
  printf '%s\n' --- 'visibility: skill' --- 'legacy role body' > "$valid/role/book-reader.md"
  printf '%s\n' --- 'visibility: skill' --- 'versioned role body' > "$valid/role/book-reader_1.md"

  bb "$generator" "$TMPDIR/out" "$valid=revision-one"
  cat > "$TMPDIR/expected-modules" <<'EXPECTED'
knowledge:compat:1.0.0 revision-one knowledge/compat_1.0.0.md
knowledge:method:0-1 revision-one knowledge/method_0-1.md
knowledge:method:1.2.3 revision-one knowledge/method_1.2.3.md
knowledge:method:all revision-one knowledge/method_all.md
knowledge:nested:2.4.6 revision-one knowledge/nested/2.4.6.md
knowledge:rooted:3.0.1 revision-one knowledge:rooted:3.0.1.md
role:book-reader revision-one role/book-reader.md
role:book-reader-procedure:0 revision-one role/book-reader-procedure/0.md
role:book-reader:1 revision-one role/book-reader_1.md
state:hosts:0 revision-one state/hosts/0.md
vision:nexus:0 revision-one vision/nexus/0.md
vision:nexus:0-1 revision-one vision/nexus/0-1.md
EXPECTED
  diff -u "$TMPDIR/expected-modules" "$TMPDIR/out/modules"
  grep -F 'description: First Nexus account' "$TMPDIR/out/.claude/skills/vision:nexus:0/SKILL.md"
  grep -F 'zero body' "$TMPDIR/out/.claude/skills/vision:nexus:0/SKILL.md"
  test ! -e "$TMPDIR/out/.agents/skills/vision:nexus:1"
  test ! -e "$TMPDIR/out/.agents/skills/intent:never:0"
  test ! -e "$TMPDIR/out/.agents/skills/knowledge:start:1.2.3"
  test ! -e "$TMPDIR/out/.codex/skills"
  grep -F 'hosts body' "$TMPDIR/out/.opencode/skills/state:hosts:0/SKILL.md"
  grep -F 'procedure body' "$TMPDIR/out/.pi/skills/role:book-reader-procedure:0/SKILL.md"
  for harness in .agents .claude .opencode .pi; do
    grep -Fx 'flat full body' "$TMPDIR/out/$harness/skills/knowledge:method:1.2.3/SKILL.md"
    grep -Fx 'legacy harness body' "$TMPDIR/out/$harness/skills/knowledge:compat:1.0.0/SKILL.md"
    test ! -e "$TMPDIR/out/$harness/skills/intent:compat:1.0.0"
  done
  # A harness leaves out a skill without a description: every projected skill
  # has exactly one, its own where the module gives one.
  for skill in "$TMPDIR/out"/.*/skills/*/SKILL.md; do
    test "$(sed -n '2,/^---$/p' "$skill" | grep -c '^description: .')" = 1 || {
      echo "no single description: $skill" >&2
      exit 1
    }
  done
  grep -Fx 'description: First Nexus account' "$TMPDIR/out/.agents/skills/vision:nexus:0/SKILL.md"
  grep -Fx 'description: vision:nexus:0-1' "$TMPDIR/out/.agents/skills/vision:nexus:0-1/SKILL.md"
  grep -Fx 'legacy role body' "$TMPDIR/out/.agents/skills/role:book-reader/SKILL.md"
  grep -Fx 'versioned role body' "$TMPDIR/out/.agents/skills/role:book-reader:1/SKILL.md"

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

  bad_kind_flat="$TMPDIR/bad-kind-flat"
  mkdir -p "$bad_kind_flat/vision"
  printf '%s\n' bad > "$bad_kind_flat/vision/nexus_.md"
  expect_failure bad-kind-flat "$bad_kind_flat" 'invalid kind-flat module name:'

  bad_kind_flat_version="$TMPDIR/bad-kind-flat-version"
  mkdir -p "$bad_kind_flat_version/role"
  printf '%s\n' bad > "$bad_kind_flat_version/role/nexus_1.01.3.md"
  expect_failure bad-kind-flat-version "$bad_kind_flat_version" 'invalid version:'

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

  symlinked_kind_flat="$TMPDIR/symlinked-kind-flat"
  mkdir -p "$symlinked_kind_flat/vision"
  ln -s "$symlinked/source/0.md" "$symlinked_kind_flat/vision/nexus_0.md"
  expect_failure symlinked-kind-flat "$symlinked_kind_flat" 'not a module source:'

  bad_visibility="$TMPDIR/bad-visibility"
  mkdir -p "$bad_visibility/knowledge/invalid"
  printf '%s\n' --- 'visibility: skill' 'visibility: start' --- body > "$bad_visibility/knowledge/invalid/0.md"
  expect_failure bad-visibility "$bad_visibility" 'invalid visibility in knowledge:invalid:0:'

  mixed_visibility="$TMPDIR/mixed-visibility"
  mkdir -p "$mixed_visibility/knowledge"
  printf '%s\n' --- 'visibility: skill' 'visibility: legacy-harness' --- body > "$mixed_visibility/knowledge/invalid_0.md"
  expect_failure mixed-visibility "$mixed_visibility" 'invalid visibility in knowledge:invalid:0:'

  duplicate_visibility="$TMPDIR/duplicate-visibility"
  mkdir -p "$duplicate_visibility/knowledge"
  printf '%s\n' --- 'visibility: legacy-harness' 'visibility: legacy-harness' --- body > "$duplicate_visibility/knowledge/invalid_0.md"
  expect_failure duplicate-visibility "$duplicate_visibility" 'invalid visibility in knowledge:invalid:0:'

  duplicate="$TMPDIR/duplicate"
  mkdir -p "$duplicate/vision/nexus"
  printf '%s\n' duplicate > "$duplicate/vision/nexus/0.md"
  if bb "$generator" "$TMPDIR/out-duplicate" "$valid=revision-one" "$duplicate=revision-two" \
      >"$TMPDIR/duplicate.out" 2>"$TMPDIR/duplicate.err"; then
    echo 'expected duplicate identity fixture to fail' >&2
    exit 1
  fi
  grep -F 'duplicate module ids: vision:nexus:0' "$TMPDIR/duplicate.err"

  # The new layout shares identities with both the nested and rooted forms.
  duplicate_kind_flat="$TMPDIR/duplicate-kind-flat"
  mkdir -p "$duplicate_kind_flat/vision" "$duplicate_kind_flat/knowledge"
  printf '%s\n' duplicate > "$duplicate_kind_flat/vision/nexus_0.0.0.md"
  printf '%s\n' duplicate > "$duplicate_kind_flat/knowledge/rooted_3.0.1.md"
  if bb "$generator" "$TMPDIR/out-duplicate-kind-flat" "$valid=revision-one" "$duplicate_kind_flat=revision-two" \
      >"$TMPDIR/duplicate-kind-flat.out" 2>"$TMPDIR/duplicate-kind-flat.err"; then
    echo 'expected cross-layout duplicate identities to fail' >&2
    exit 1
  fi
  grep -F 'duplicate module ids: knowledge:rooted:3.0.1 vision:nexus:0 vision:nexus:0.0.0' \
    "$TMPDIR/duplicate-kind-flat.err"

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
