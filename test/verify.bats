setup() { load test_helper; cd "$REPO_ROOT"; export GROUNDCREW_NO_COLOR=1; export GROUNDCREW_CLAUDE_DIR="$BATS_TEST_TMPDIR/no-claude-kit"; }

@test "verify::tool passes for an existing tool" {
  run bash -c 'source lib/log.sh; source VERIFY.sh; verify::tool bash'
  [ "$status" -eq 0 ]
}

@test "verify::run fails when a required tool is missing" {
  # Probe reports everything missing.
  run bash -c 'source lib/log.sh; source lib/detect.sh; source VERIFY.sh;
    GROUNDCREW_VERIFY_PROBE="false" verify::run'
  [ "$status" -ne 0 ]
  [[ "$output" == *"✗"* ]]   # summary printed to stderr (bats merges into $output)
}

@test "verify::run passes when probe reports all present" {
  run bash -c 'source lib/log.sh; source lib/detect.sh; source VERIFY.sh;
    GROUNDCREW_VERIFY_PROBE="true" verify::run'
  [ "$status" -eq 0 ]
}

@test "verify::run skips the claude-kit checks when claude-kit is not installed" {
  run bash -c "source lib/log.sh; source lib/detect.sh; source VERIFY.sh;
    GROUNDCREW_CLAUDE_DIR='$BATS_TEST_TMPDIR/none' GROUNDCREW_VERIFY_PROBE=true verify::run"
  [ "$status" -eq 0 ]
  [[ "$output" != *"weekly jobs"* ]]
}

@test "verify::run fails when claude-kit is installed but its weekly pieces are missing" {
  d="$BATS_TEST_TMPDIR/dotclaude"; mkdir -p "$d/hooks"; touch "$d/hooks/session-context.py"
  run bash -c "source lib/log.sh; source lib/detect.sh; source VERIFY.sh;
    GROUNDCREW_CLAUDE_DIR='$d' GROUNDCREW_WORKSPACE_DIR='$BATS_TEST_TMPDIR/ws' GROUNDCREW_VERIFY_PROBE=true verify::run"
  [ "$status" -ne 0 ]
  [[ "$output" == *"weekly-offers.py missing"* ]]
  [[ "$output" == *"workspace root"*"missing"* ]]
}

@test "verify::run passes a complete claude-kit install, warning about schedule and fetch only" {
  d="$BATS_TEST_TMPDIR/dotclaude"; ws="$BATS_TEST_TMPDIR/ws"
  mkdir -p "$d/hooks" "$d/skill-scout" "$d/usage-review" "$ws"
  touch "$d/hooks/session-context.py" "$d/hooks/weekly-offers.py" "$d/hooks/workspace-root.py" "$d/hooks/context-meter.py" \
    "$d/skill-scout/skill_scout.py" "$d/usage-review/summarize.py" "$ws/CLAUDE.md"
  cp payload/claude/usage-review/weekly.sh "$d/usage-review/"
  run bash -c "source lib/log.sh; source lib/detect.sh; source VERIFY.sh;
    GROUNDCREW_CLAUDE_DIR='$d' GROUNDCREW_WORKSPACE_DIR='$ws' GROUNDCREW_LAUNCHAGENTS_DIR='$BATS_TEST_TMPDIR/la' \
    PATH='/usr/bin:/bin' GROUNDCREW_VERIFY_PROBE=true verify::run"
  [ "$status" -eq 0 ]
  [[ "$output" == *"friction audit not fetched yet"* ]]
}
