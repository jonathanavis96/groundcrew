# context-meter.py: the status line (model and context fill) and the
# UserPromptSubmit warning once a session's context passes 300k tokens.
setup() {
  load test_helper
  export HOME="$BATS_TEST_TMPDIR/home"
  mkdir -p "$HOME/.claude"
  export GROUNDCREW_CLAUDE_DIR="$HOME/.claude"
  METER="$REPO_ROOT/payload/claude/hooks/context-meter.py"
  T="$BATS_TEST_TMPDIR/t.jsonl"
}

# _turn INPUT CACHE_READ CACHE_WRITE [SIDECHAIN]: append one assistant reply.
_turn() {
  printf '{"type":"assistant","isSidechain":%s,"message":{"model":"claude-opus-5-5","usage":{"input_tokens":%s,"cache_read_input_tokens":%s,"cache_creation_input_tokens":%s,"output_tokens":9}}}\n' \
    "${4:-false}" "$1" "$2" "$3" >> "$T"
}

_prompt() {  # _prompt SESSION
  printf '{"hook_event_name":"UserPromptSubmit","session_id":"%s","transcript_path":"%s","prompt":"hi"}' "$1" "$T" \
    | python3 "$METER" prompt
}

@test "status line shows the model, the context of the last reply and the compact window" {
  echo '{"autoCompactWindow": 400000}' > "$HOME/.claude/settings.json"
  _turn 10 1000 500
  _turn 2000 160000 10000
  _turn 5 999999 0 true   # a sub-agent reply never counts
  run bash -c "printf '{\"model\":{\"display_name\":\"Opus 5.5\"},\"transcript_path\":\"%s\",\"workspace\":{\"current_dir\":\"/x/my-project\"}}' '$T' | python3 '$METER' statusline"
  [ "$status" -eq 0 ]
  [ "$output" = "Opus 5.5 | context 172k of 400k (43%) | my-project" ]
}

@test "status line reads a settings.json saved with a byte order mark (Windows PowerShell, Notepad)" {
  printf '\xef\xbb\xbf{"autoCompactWindow": 400000}' > "$HOME/.claude/settings.json"
  _turn 2000 160000 10000
  run bash -c "printf '{\"model\":{\"display_name\":\"Opus 5.5\"},\"transcript_path\":\"%s\"}' '$T' | python3 '$METER' statusline"
  [ "$output" = "Opus 5.5 | context 172k of 400k (43%)" ]
}

@test "status line never shows a compact window above the 600000 maximum" {
  echo '{"autoCompactWindow": 900000}' > "$HOME/.claude/settings.json"
  _turn 2000 160000 10000
  run bash -c "printf '{\"model\":{\"display_name\":\"Opus 5.5\"},\"transcript_path\":\"%s\"}' '$T' | python3 '$METER' statusline"
  [ "$output" = "Opus 5.5 | context 172k of 600k (29%)" ]
}

@test "status line shows a compact window below 400000 as the user set it" {
  echo '{"autoCompactWindow": 250000}' > "$HOME/.claude/settings.json"
  _turn 2000 160000 10000
  run bash -c "printf '{\"model\":{\"display_name\":\"Opus 5.5\"},\"transcript_path\":\"%s\"}' '$T' | python3 '$METER' statusline"
  [ "$output" = "Opus 5.5 | context 172k of 250k (69%)" ]
}

@test "status line prefers Claude Code's own context figures and falls back to the model window" {
  run bash -c "printf '{\"model\":{\"id\":\"claude-sonnet-5-5\"},\"context_window\":{\"context_window_size\":200000,\"current_usage\":{\"input_tokens\":50000,\"cache_read_input_tokens\":0,\"cache_creation_input_tokens\":0}}}' | python3 '$METER' statusline"
  [ "$status" -eq 0 ]
  [ "$output" = "claude-sonnet-5-5 | context 50k of 200k (25%)" ]
}

@test "status line with no transcript or junk input still prints and exits 0" {
  run bash -c "printf '{\"model\":{\"display_name\":\"Opus 5.5\"},\"transcript_path\":\"/nowhere.jsonl\"}' | python3 '$METER' statusline"
  [ "$status" -eq 0 ]
  [ "$output" = "Opus 5.5" ]
  run bash -c "printf 'not json' | python3 '$METER' statusline"
  [ "$status" -eq 0 ]
  [ "$output" = "?" ]
}

@test "no warning under 300k" {
  _turn 1000 290000 5000
  run _prompt s1
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "warns once past 300k, again only after another 50k" {
  _turn 1000 300000 9000
  run _prompt s1
  [ "$status" -eq 0 ]
  echo "$output" | python3 -c 'import json,sys; d=json.load(sys.stdin); assert "/clear" in d["systemMessage"] and "310k" in d["systemMessage"]; assert d["hookSpecificOutput"]["hookEventName"]=="UserPromptSubmit"'
  _turn 1000 320000 9000
  run _prompt s1
  [ -z "$output" ]
  _turn 1000 350000 9000
  run _prompt s1
  [ -n "$output" ]
  # Another session warns on its own.
  run _prompt s2
  [ -n "$output" ]
}

@test "after /compact the warning comes back when the context grows past the line again" {
  _turn 1000 410000 0          # band 2
  run _prompt c1
  [ -n "$output" ]
  _turn 1000 40000 0           # compacted below the line
  run _prompt c1
  [ -z "$output" ]
  _turn 1000 310000 0          # band 0 again: warn
  run _prompt c1
  [ -n "$output" ]
}

@test "a compaction that stays above the line lowers the band without warning" {
  _turn 1000 410000 0          # band 2
  run _prompt c2
  [ -n "$output" ]
  _turn 1000 330000 0          # compacted to band 0: no warning
  run _prompt c2
  [ -z "$output" ]
  _turn 1000 360000 0          # band 1: warn
  run _prompt c2
  [ -n "$output" ]
}

@test "a newest reply bigger than the first read window is still found" {
  _turn 1000 100000 0
  python3 -c 'import json; print(json.dumps({"type":"assistant","message":{"content":[{"type":"text","text":"x"*700000}],"usage":{"input_tokens":1000,"cache_read_input_tokens":350000,"cache_creation_input_tokens":0}}}))' >> "$T"
  run _prompt big
  [ -n "$output" ]
  [[ "$output" == *351k* ]]
}

@test "a non-ASCII digit in a threshold falls back to the default" {
  _turn 1000 310000 0
  GROUNDCREW_CONTEXT_WARN=² run _prompt u1
  [ "$status" -eq 0 ]
  [ -n "$output" ]
}

@test "thresholds come from the environment" {
  _turn 1000 60000 0
  GROUNDCREW_CONTEXT_WARN=50000 run _prompt s3
  [ -n "$output" ]
}

@test "a cut first line and garbage in the transcript do not break the warning" {
  printf 'tial line}\n{broken\n' > "$T"
  _turn 1000 330000 0
  printf '{"type":"user","message":{"content":"hi"}}\n' >> "$T"
  run _prompt s4
  [ "$status" -eq 0 ]
  [ -n "$output" ]
}

@test "a missing transcript is silent and exits 0" {
  run bash -c "printf '{\"session_id\":\"x\",\"transcript_path\":\"/nowhere\"}' | python3 '$METER' prompt"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "settings-additions wires the status line, the warning hook, model and effort" {
  S="$REPO_ROOT/payload/claude/settings-additions.json"
  python3 - "$S" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert d["model"] == "opus" and d["effortLevel"] == "medium"
assert d["autoCompactWindow"] == 400000
assert "context-meter.py statusline" in d["statusLine"]["command"]
cmds = [h["command"] for e in d["hooks"]["UserPromptSubmit"] for h in e["hooks"]]
assert any("context-meter.py prompt" in c for c in cmds), cmds
PY
}

@test "the cache-guard example config blocks from the same 300000 tokens the context warning starts at" {
  python3 -c 'import json,sys; assert json.load(open(sys.argv[1]))["min_context_tokens_to_block"] == 300000' "$REPO_ROOT/payload/claude/cache-guard/config/config.json.example"
}

@test "a compact window the user set below 400000 pulls the warning down to three quarters of it" {
  echo '{"autoCompactWindow": 200000}' > "$HOME/.claude/settings.json"
  _turn 1000 140000 0          # 141k: below 150k, silent
  run _prompt w1
  [ -z "$output" ]
  _turn 1000 150000 0          # 151k: past 150k, warns although far below 300k
  run _prompt w1
  [ -n "$output" ]
}

@test "with a compact window of 400000 or more the warning starts at 300000" {
  echo '{"autoCompactWindow": 600000}' > "$HOME/.claude/settings.json"
  _turn 1000 290000 0
  run _prompt w2
  [ -z "$output" ]
  _turn 1000 300000 0
  run _prompt w2
  [ -n "$output" ]
}
