# The weekly skill-scout sweep and the two SessionStart hooks that ship with
# claude-kit: workspace-root.py (wrong-folder correction) and weekly-offers.py
# (once-a-week skill offer and usage-report notice).
setup() {
  load test_helper
  export HOME="$BATS_TEST_TMPDIR/home"
  mkdir -p "$HOME/Claude"
  export GROUNDCREW_CLAUDE_DIR="$HOME/.claude"
  export GROUNDCREW_WORKSPACE_DIR="$HOME/Claude"
  HOOKS="$REPO_ROOT/payload/claude/hooks"
  SCOUT="$REPO_ROOT/payload/claude/skill-scout/skill_scout.py"
  FIX="$REPO_ROOT/test/fixtures/skill-scout"
}

_session_start() {  # _session_start HOOK CWD [SOURCE]
  printf '{"hook_event_name":"SessionStart","source":"%s","cwd":"%s"}' "${3:-startup}" "$2" \
    | python3 "$HOOKS/$1"
}

# --- skill-scout --------------------------------------------------------------

@test "skill-scout keeps only typed user prompts, first line, truncated, with repeat counts" {
  mkdir -p "$GROUNDCREW_CLAUDE_DIR/projects/-home-me-proj/sess/subagents"
  cp "$FIX/session.jsonl" "$GROUNDCREW_CLAUDE_DIR/projects/-home-me-proj/"
  printf '%s\n' '{"type":"user","timestamp":"2026-11-30T09:00:00Z","message":{"content":"SUBAGENT PROMPT"}}' \
    > "$GROUNDCREW_CLAUDE_DIR/projects/-home-me-proj/sess/subagents/agent-1.jsonl"
  mkdir -p "$GROUNDCREW_CLAUDE_DIR/skills/status-email" "$GROUNDCREW_CLAUDE_DIR/plugins"
  echo "---" > "$GROUNDCREW_CLAUDE_DIR/skills/status-email/SKILL.md"
  echo '{"version":2,"plugins":{"skill-creator@claude-plugins-official":[]}}' \
    > "$GROUNDCREW_CLAUDE_DIR/plugins/installed_plugins.json"

  run python3 "$SCOUT" --days 36500
  [ "$status" -eq 0 ]
  d="$GROUNDCREW_CLAUDE_DIR/skill-scout/digest.md"
  [ -f "$d" ]
  grep -qx -- '- write the weekly status email for the team (x2)' "$d"
  grep -q -- '^- Turn the invoice CSV into a summary table x' "$d"
  # Cut to ~120 characters.
  [ "$(grep 'invoice CSV' "$d" | wc -c)" -le 126 ]
  # Second lines, tool results, hooks, reminders, commands, meta, sidechain
  # and sub-agent prompts never make it in.
  for junk in "usual sections" "TOOL RESULT" "/clear" "COMMAND OUTPUT" "META TEXT" \
              "REMINDER TEXT" "HOOK TEXT" "ASSISTANT TEXT" "SIDECHAIN" "SUBAGENT" "HALF"; do
    ! grep -q "$junk" "$d"
  done
  [ "$(grep -c '^- ' "$d")" -eq 2 ]
  grep -qx 'status-email' "$d"
  grep -qx 'skill-creator' "$d"
}

@test "skill-scout drops prompts older than the window" {
  mkdir -p "$GROUNDCREW_CLAUDE_DIR/projects/p"
  cp "$FIX/session.jsonl" "$GROUNDCREW_CLAUDE_DIR/projects/p/"
  # The fixture's prompts are dated 2026-11-30/12-01; a 0-day window excludes them.
  run python3 "$SCOUT" --days 0
  [ "$status" -eq 0 ]
  grep -q '(no prompts in this window)' "$GROUNDCREW_CLAUDE_DIR/skill-scout/digest.md"
}

@test "skill-scout caps the digest at 60 prompt lines" {
  mkdir -p "$GROUNDCREW_CLAUDE_DIR/projects/p"
  for i in $(seq 1 80); do
    printf '{"type":"user","timestamp":"2026-12-01T10:%02d:00Z","message":{"content":"job number %s"}}\n' "$((i % 60))" "$i"
  done > "$GROUNDCREW_CLAUDE_DIR/projects/p/s.jsonl"
  run python3 "$SCOUT" --days 36500
  [ "$status" -eq 0 ]
  [ "$(grep -c '^- ' "$GROUNDCREW_CLAUDE_DIR/skill-scout/digest.md")" -eq 60 ]
}

# --- workspace-root.py ----------------------------------------------------------

@test "workspace-root is silent when the session starts inside ~/Claude" {
  mkdir -p "$HOME/Claude/proj/sub"
  run _session_start workspace-root.py "$HOME/Claude/proj/sub"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  run _session_start workspace-root.py "$HOME/Claude"
  [ -z "$output" ]
}

@test "workspace-root corrects a session that starts in the home folder" {
  run _session_start workspace-root.py "$HOME"
  [ "$status" -eq 0 ]
  [[ "$output" == *'"additionalContext"'* ]]
  [[ "$output" == *"outside the workspace root $HOME/Claude"* ]]
  [[ "$output" == *"For future chats"* ]]
}

@test "workspace-root corrects / and a Downloads folder" {
  run _session_start workspace-root.py /
  [[ "$output" == *"outside the workspace root"* ]]
  mkdir -p "$HOME/Downloads"
  run _session_start workspace-root.py "$HOME/Downloads"
  [[ "$output" == *"outside the workspace root"* ]]
}

@test "workspace-root gives a git repo elsewhere one gentle line, never the correction" {
  mkdir -p "$HOME/code/app/.git" "$HOME/code/app/src"
  run _session_start workspace-root.py "$HOME/code/app/src"
  [ "$status" -eq 0 ]
  [[ "$output" == *"That is fine; work here as normal"* ]]
  [[ "$output" == *"Never move it unasked"* ]]
  [[ "$output" != *"Do the work under"* ]]
}

@test "workspace-root does not count a git repo at the home folder itself" {
  mkdir -p "$HOME/.git"
  run _session_start workspace-root.py "$HOME"
  [[ "$output" == *"Do the work under"* ]]
}

@test "workspace-root stays quiet on resume and compact" {
  run _session_start workspace-root.py "$HOME" resume
  [ -z "$output" ]
  run _session_start workspace-root.py "$HOME" compact
  [ -z "$output" ]
}

@test "workspace-root fails open on garbage input" {
  run bash -c "echo 'not json' | (cd '$HOME/Claude' && python3 '$HOOKS/workspace-root.py')"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

# --- weekly-offers.py -----------------------------------------------------------

_digest() {
  mkdir -p "$GROUNDCREW_CLAUDE_DIR/skill-scout"
  printf '# digest\n## Prompts\n- write the status email (x3)\n' > "$GROUNDCREW_CLAUDE_DIR/skill-scout/digest.md"
}

@test "weekly-offers offers skills once per week, then stays silent" {
  _digest
  export GROUNDCREW_NOW="$(date +%Y-%m-%dT%H:%M:%S)"
  run _session_start weekly-offers.py "$HOME/Claude"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Weekly skill check"* ]]
  [[ "$output" == *"skill-creator"* ]]
  [[ "$output" == *"declined.txt"* ]]
  grep -q skill_offer_week "$GROUNDCREW_CLAUDE_DIR/skill-scout/state.json"
  run _session_start weekly-offers.py "$HOME/Claude"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "weekly-offers offers again the next week" {
  _digest
  GROUNDCREW_NOW=2026-11-30T09:00:00 _session_start weekly-offers.py "$HOME/Claude" >/dev/null
  touch "$GROUNDCREW_CLAUDE_DIR/skill-scout/digest.md"
  run env GROUNDCREW_NOW=2026-12-07T09:00:00 bash -c "printf '{\"source\":\"startup\"}' | python3 '$HOOKS/weekly-offers.py'"
  [[ "$output" == *"Weekly skill check"* ]]
}

@test "weekly-offers runs the sweep itself when the digest is missing" {
  mkdir -p "$GROUNDCREW_CLAUDE_DIR/skill-scout" "$GROUNDCREW_CLAUDE_DIR/projects/p"
  cp "$SCOUT" "$GROUNDCREW_CLAUDE_DIR/skill-scout/skill_scout.py"
  printf '{"type":"user","timestamp":"%s","message":{"content":"tidy the invoices folder"}}\n' \
    "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$GROUNDCREW_CLAUDE_DIR/projects/p/s.jsonl"
  run _session_start weekly-offers.py "$HOME/Claude"
  [ "$status" -eq 0 ]
  grep -q 'tidy the invoices folder' "$GROUNDCREW_CLAUDE_DIR/skill-scout/digest.md"
  [[ "$output" == *"Weekly skill check"* ]]
}

@test "weekly-offers rebuilds a digest from last week's cycle before using this week's offer" {
  mkdir -p "$GROUNDCREW_CLAUDE_DIR/skill-scout" "$GROUNDCREW_CLAUDE_DIR/projects/p"
  cp "$SCOUT" "$GROUNDCREW_CLAUDE_DIR/skill-scout/skill_scout.py"
  # Last Monday's sweep found nothing; it is under 7 days old but from the previous week.
  printf '# digest\n(no prompts in this window)\n' > "$GROUNDCREW_CLAUDE_DIR/skill-scout/digest.md"
  # Pin "now" to 07:00 this Monday, before the 08:00 sweep; the digest is
  # last Monday's 08:00 run, 6 days 23 hours old.
  local monday
  monday="$(date -d "$(date +%F) -$(( $(date +%u) - 1 )) days" +%F)"
  export GROUNDCREW_NOW="${monday}T07:00:00"
  touch -d "$(date -d "$monday -7 days" +%F) 08:00" "$GROUNDCREW_CLAUDE_DIR/skill-scout/digest.md"
  printf '{"type":"user","timestamp":"%s","message":{"content":"tidy the invoices folder"}}\n' \
    "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$GROUNDCREW_CLAUDE_DIR/projects/p/s.jsonl"
  run _session_start weekly-offers.py "$HOME/Claude"
  [ "$status" -eq 0 ]
  grep -q 'tidy the invoices folder' "$GROUNDCREW_CLAUDE_DIR/skill-scout/digest.md"
  [[ "$output" == *"Weekly skill check"* ]]
}

@test "weekly-offers stays silent while another session's hook holds the state lock" {
  mkdir -p "$GROUNDCREW_CLAUDE_DIR/skill-scout"
  printf '# digest\n- tidy the invoices folder (x3)\n' > "$GROUNDCREW_CLAUDE_DIR/skill-scout/digest.md"
  exec 9>"$GROUNDCREW_CLAUDE_DIR/skill-scout/state.lock"
  flock -n 9
  run _session_start weekly-offers.py "$HOME/Claude"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  flock -u 9
  exec 9>&-
  run _session_start weekly-offers.py "$HOME/Claude"
  [[ "$output" == *"Weekly skill check"* ]]
}

@test "weekly-offers says nothing about an empty week" {
  mkdir -p "$GROUNDCREW_CLAUDE_DIR/skill-scout"
  printf '## Prompts\n(no prompts in this window)\n' > "$GROUNDCREW_CLAUDE_DIR/skill-scout/digest.md"
  run _session_start weekly-offers.py "$HOME/Claude"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "weekly-offers points at this week's usage report once" {
  mkdir -p "$HOME/Claude/usage-review"
  echo "# Usage review" > "$HOME/Claude/usage-review/latest.md"
  run _session_start weekly-offers.py "$HOME/Claude"
  [[ "$output" == *"Weekly usage report"* ]]
  [[ "$output" == *"$HOME/Claude/usage-review/latest.md"* ]]
  run _session_start weekly-offers.py "$HOME/Claude"
  [ -z "$output" ]
}

@test "weekly-offers ignores a usage report from an earlier week" {
  mkdir -p "$HOME/Claude/usage-review"
  echo "# Usage review" > "$HOME/Claude/usage-review/latest.md"
  touch -d '14 days ago' "$HOME/Claude/usage-review/latest.md"
  run _session_start weekly-offers.py "$HOME/Claude"
  [[ "$output" != *"Weekly usage report"* ]]
}

@test "weekly-offers starts a missed usage review in the background, once a day" {
  mkdir -p "$GROUNDCREW_CLAUDE_DIR/usage-review"
  printf '#!/usr/bin/env bash\necho run >> "%s"\n' "$BATS_TEST_TMPDIR/ran" \
    > "$GROUNDCREW_CLAUDE_DIR/usage-review/weekly.sh"
  run _session_start weekly-offers.py "$HOME/Claude"
  for _ in 1 2 3 4 5 6 7 8 9 10; do [ -f "$BATS_TEST_TMPDIR/ran" ] && break; sleep 0.2; done
  [ "$(wc -l < "$BATS_TEST_TMPDIR/ran")" -eq 1 ]
  run _session_start weekly-offers.py "$HOME/Claude"
  sleep 0.5
  [ "$(wc -l < "$BATS_TEST_TMPDIR/ran")" -eq 1 ]
}

@test "weekly-offers does not rerun the usage review when this week's report exists" {
  mkdir -p "$GROUNDCREW_CLAUDE_DIR/usage-review" "$HOME/Claude/usage-review"
  echo "# Usage review" > "$HOME/Claude/usage-review/latest.md"
  printf '#!/usr/bin/env bash\necho run >> "%s"\n' "$BATS_TEST_TMPDIR/ran" \
    > "$GROUNDCREW_CLAUDE_DIR/usage-review/weekly.sh"
  run _session_start weekly-offers.py "$HOME/Claude"
  sleep 0.5
  [ ! -f "$BATS_TEST_TMPDIR/ran" ]
}

# --- usage-review summary ---------------------------------------------------------

@test "usage-review summarize writes a short plain-English latest.md" {
  out="$BATS_TEST_TMPDIR/ur"; mkdir -p "$out"
  cat > "$out/snapshot-2026-11-30.json" <<'JSON'
{"corpus": {"main_sessions": 12, "projects": 3},
 "token_burn": {"total": {"total": 1000}, "main_thread_share": 0.8},
 "permission_friction": {"real_denials": 2},
 "reread_files": {"top": [{"name": "big.py", "reads": 9}]},
 "redelegation": {"instances": 0},
 "skill_gaps": {"gaps": [{"skill": "verify", "gap_sessions": 1}]}}
JSON
  touch "$out/report-2026-11-30.html"
  run python3 "$REPO_ROOT/payload/claude/usage-review/summarize.py" "$out"
  [ "$status" -eq 0 ]
  f="$out/latest.md"
  grep -q 'Usage review, 2026-11-30' "$f"
  grep -q 'report-2026-11-30.html' "$f"
  grep -q '12 sessions across 3 projects' "$f"
  grep -q '80% of your tokens' "$f"
  grep -q 'big.py (9 times)' "$f"
  grep -q 'verify' "$f"
  ! grep -q 'started their own helpers' "$f"
  [ "$(wc -l < "$f")" -lt 15 ]
}
