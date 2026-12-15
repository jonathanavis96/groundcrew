# Error-handling regressions in the payload's Python hooks: each of these used
# to fail silently (a dropped message, a skipped gate, a wrong exit status).
setup() {
  load test_helper
  export HOME="$BATS_TEST_TMPDIR/home"
  mkdir -p "$HOME"
  export VAULT="$BATS_TEST_TMPDIR/vault"
  mkdir -p "$VAULT/_Agent_System"
  export CLAUDE_VAULT_DIR="$VAULT"
  export CLAUDE_PROJECT_DIR="$BATS_TEST_TMPDIR/nowhere"
  HOOKS="$REPO_ROOT/payload/claude/hooks"
  VAULTKIT="$REPO_ROOT/payload/claude/vault"
}

# A linter that always reports one new ERROR.
_fake_linter_with_error() {
  cat >"$VAULT/_Agent_System/vault_lint.py" <<'PY'
import json
print(json.dumps({"new": [{"severity": "ERROR", "path": "a.md", "line": 1, "code": "x", "message": "bad"}], "all_count": 1}))
PY
}

@test "stop_vault_lint blocks a vault write despite a half-written transcript line" {
  _fake_linter_with_error
  T="$BATS_TEST_TMPDIR/t.jsonl"
  printf '%s\n' \
    '{"type":"user","message":{"role":"user","content":"go"}}' \
    "{\"message\":{\"role\":\"assistant\",\"content\":[{\"type\":\"tool_use\",\"name\":\"Write\",\"input\":{\"file_path\":\"$VAULT/a.md\"}}]}}" \
    '{"message":{"role":"assistant","content":[{"ty' >"$T"
  run bash -c "echo '{\"transcript_path\":\"$T\"}' | python3 '$VAULTKIT/stop_vault_lint.py'"
  [ "$status" -eq 0 ]
  [[ "$output" == *'"decision": "block"'* ]]
}

@test "stop_vault_lint counts a shell write to the vault via ~/" {
  _fake_linter_with_error
  mkdir -p "$HOME/ObsidianVault/_Agent_System"
  cp "$VAULT/_Agent_System/vault_lint.py" "$HOME/ObsidianVault/_Agent_System/"
  unset CLAUDE_VAULT_DIR
  T="$BATS_TEST_TMPDIR/t.jsonl"
  printf '%s\n' \
    '{"type":"user","message":{"role":"user","content":"go"}}' \
    '{"message":{"role":"assistant","content":[{"type":"tool_use","name":"Bash","input":{"command":"echo x >> ~/ObsidianVault/log.md"}}]}}' >"$T"
  run bash -c "echo '{\"transcript_path\":\"$T\"}' | python3 '$VAULTKIT/stop_vault_lint.py'"
  [ "$status" -eq 0 ]
  [[ "$output" == *'"decision": "block"'* ]]
}

@test "stop_vault_lint reports a crashed linter instead of passing silently" {
  echo 'raise SystemExit("linter exploded")' >"$VAULT/_Agent_System/vault_lint.py"
  run bash -c "echo '{}' | python3 '$VAULTKIT/stop_vault_lint.py'"
  [ "$status" -eq 0 ]
  [[ "$output" == *"did not run cleanly"* ]]
  [[ "$output" == *"linter exploded"* ]]
}

@test "stop_vault_lint tolerates a finding with missing keys" {
  echo 'print("{\"new\": [{\"severity\": \"ERROR\"}]}")' >"$VAULT/_Agent_System/vault_lint.py"
  run bash -c "echo '{}' | python3 '$VAULTKIT/stop_vault_lint.py'"
  [ "$status" -eq 0 ]
  [[ "$output" == *"1 new error"* ]]
}

@test "memory gate keeps the sweep report when it also warns about a dirty tree" {
  : >"$VAULT/Phantom.md"
  R="$BATS_TEST_TMPDIR/r"
  git init -q --template= "$R"
  echo hi >"$R/f.txt"
  T="$BATS_TEST_TMPDIR/t.jsonl"
  printf '%s\n' \
    '{"type":"user","message":{"role":"user","content":"go"}}' \
    "{\"message\":{\"role\":\"assistant\",\"content\":[{\"type\":\"tool_use\",\"name\":\"Write\",\"input\":{\"file_path\":\"$R/f.txt\"}}]}}" >"$T"
  run bash -c "echo '{\"transcript_path\":\"$T\"}' | CLAUDE_VAULT_SWEEP=1 python3 '$HOOKS/claude-vault-memory-gate.py'"
  [ "$status" -eq 0 ]
  [ ! -e "$VAULT/Phantom.md" ]
  [[ "$output" == *"Removed 1 empty phantom"* ]]
  [[ "$output" == *"Left uncommitted edits"* ]]
}

@test "memory gate sees a shell write to the vault via ~/ as a sync" {
  unset CLAUDE_VAULT_DIR
  mkdir -p "$HOME/ObsidianVault"
  T="$BATS_TEST_TMPDIR/t.jsonl"
  printf '%s\n' \
    '{"type":"user","message":{"role":"user","content":"go"}}' \
    '{"message":{"role":"assistant","content":[{"type":"tool_use","name":"Bash","input":{"command":"git commit -m x"}}]}}' \
    '{"message":{"role":"assistant","content":[{"type":"tool_use","name":"Bash","input":{"command":"echo done >> ~/ObsidianVault/log.md"}}]}}' >"$T"
  run bash -c "echo '{\"transcript_path\":\"$T\"}' | python3 '$HOOKS/claude-vault-memory-gate.py'"
  [ "$status" -eq 0 ]
  [[ "$output" != *'"decision": "block"'* ]]
}

@test "wikilink guard scans NotebookEdit new_source" {
  run bash -c "echo '{\"tool_name\":\"NotebookEdit\",\"tool_input\":{\"notebook_path\":\"$VAULT/n.ipynb\",\"new_source\":\"see [[reference_foo]]\"}}' | python3 '$HOOKS/vault-slug-wikilink-guard.py'"
  [ "$status" -eq 0 ]
  [[ "$output" == *'"decision": "block"'* ]]
}

@test "ccg watch-once exits 0 after sending a warning" {
  S="$HOME/.claude/cache-guard/sessions"
  mkdir -p "$S"
  printf '{"session_id":"s1","last_model_activity_ts":1,"estimated_context_tokens":999999999}\n' >"$S/s1.json"
  export CCG_NOTIFY_HELPER="$BATS_TEST_TMPDIR/notify"
  printf '#!/bin/sh\nexit 0\n' >"$CCG_NOTIFY_HELPER"
  chmod +x "$CCG_NOTIFY_HELPER"
  run python3 "$REPO_ROOT/payload/claude/cache-guard/scripts/ccg.py" watch-once
  [ "$status" -eq 0 ]
  ls "$HOME/.claude/cache-guard/warnings/"s1*.json
}

@test "ccg watch-once skips a session file with a corrupt timestamp and still warns on the rest" {
  S="$HOME/.claude/cache-guard/sessions"
  mkdir -p "$S"
  printf '{"session_id":"a1","ended_at_ts":"garbage","last_model_activity_ts":1,"estimated_context_tokens":999999999}\n' >"$S/a1.json"
  printf '{"session_id":"s1","last_model_activity_ts":1,"estimated_context_tokens":999999999}\n' >"$S/s1.json"
  export CCG_NOTIFY_HELPER="$BATS_TEST_TMPDIR/notify"
  printf '#!/bin/sh\nexit 0\n' >"$CCG_NOTIFY_HELPER"
  chmod +x "$CCG_NOTIFY_HELPER"
  run python3 "$REPO_ROOT/payload/claude/cache-guard/scripts/ccg.py" watch-once
  [ "$status" -eq 0 ]
  ls "$HOME/.claude/cache-guard/warnings/"s1*.json
}

@test "webfetch guard survives a non-object payload and wrong-typed fields" {
  run bash -c "echo '[]' | python3 '$HOOKS/webfetch-guard.py'"
  [ "$status" -eq 0 ]
  # A non-string url must still be constrained, not crash (a crash lets the fetch through).
  run bash -c "echo '{\"tool_name\":\"WebFetch\",\"tool_input\":{\"url\":5,\"prompt\":7}}' | python3 '$HOOKS/webfetch-guard.py'"
  [ "$status" -eq 0 ]
  [[ "$output" == *'"updatedInput"'* ]]
  run bash -c "echo '{\"tool_name\":\"WebFetch\",\"tool_input\":\"x\"}' | CLAUDE_WEBFETCH_MODE=deny python3 '$HOOKS/webfetch-guard.py'"
  [ "$status" -eq 0 ]
  [[ "$output" == *'"permissionDecision": "deny"'* ]]
}

@test "vault_lint refuses a corrupt baseline instead of treating it as empty" {
  printf '# Note\n- [~] x\n' >"$VAULT/n.md"
  printf '["truncated' >"$BATS_TEST_TMPDIR/base.json"
  run python3 "$VAULTKIT/vault_lint.py" "$VAULT" --baseline "$BATS_TEST_TMPDIR/base.json"
  [ "$status" -eq 2 ]
  [[ "$output" == *"unreadable"* ]]
}

@test "webfetch guard points at tools an install has, never fetchurl" {
  run bash -c "echo '{\"tool_name\":\"WebFetch\",\"tool_input\":{\"url\":\"https://example.com/a\",\"prompt\":\"p\"}}' | python3 '$HOOKS/webfetch-guard.py'"
  [ "$status" -eq 0 ]
  [[ "$output" == *'curl -sL'* ]]
  [[ "$output" != *fetchurl* ]]
  run bash -c "echo '{\"tool_name\":\"WebFetch\",\"tool_input\":{\"url\":\"https://example.com/a\"}}' | CLAUDE_WEBFETCH_MODE=deny python3 '$HOOKS/webfetch-guard.py'"
  [[ "$output" == *'curl -sL https://example.com/a'* ]]
  [[ "$output" != *fetchurl* ]]
}

# A cold session state for ccg hook-prompt: idle since 1970, the given size.
_ccg_cold_state() {
  # ccg names the state file itself (session id plus a hash): let a first
  # prompt create it, then make it cold and sized.
  _ccg_prompt "/help" >/dev/null
  python3 - "$HOME/.claude/cache-guard/sessions" "$1" "$2" <<'PY'
import json, sys
from pathlib import Path
(f,) = Path(sys.argv[1]).glob("c1*.json")
d = json.loads(f.read_text())
d.update(last_model_activity_ts=1, updated_at_ts=1,
         estimated_context_tokens=int(sys.argv[2]), transcript_size_bytes=int(sys.argv[3]))
f.write_text(json.dumps(d))
PY
  export CCG_NOTIFY_HELPER="$BATS_TEST_TMPDIR/notify"
  printf '#!/bin/sh\nexit 0\n' >"$CCG_NOTIFY_HELPER"
  chmod +x "$CCG_NOTIFY_HELPER"
}

_ccg_prompt() {
  printf '{"session_id":"c1","hook_event_name":"UserPromptSubmit","prompt":"%s"}' "$1" \
    | python3 "$REPO_ROOT/payload/claude/cache-guard/scripts/ccg.py" hook-prompt
}

@test "ccg: a known token count decides alone; a long transcript with a small context is not blocked" {
  _ccg_cold_state 50000 99000000
  run _ccg_prompt "carry on"
  [ "$status" -eq 0 ]
  [[ "$output" != *'"decision": "block"'* ]]
  _ccg_cold_state 250000 1000
  run _ccg_prompt "carry on"
  [[ "$output" == *'"decision": "block"'* ]]
}

@test "ccg: transcript bytes still decide when the token count is unknown" {
  _ccg_cold_state 0 99000000
  run _ccg_prompt "carry on"
  [[ "$output" == *'"decision": "block"'* ]]
}

@test "ccg: /compact resets the cold clock so the next prompt is not blocked" {
  _ccg_cold_state 250000 1000
  run _ccg_prompt "/compact"
  [ "$status" -eq 0 ]
  [[ "$output" != *'"decision": "block"'* ]]
  run _ccg_prompt "carry on"
  [[ "$output" != *'"decision": "block"'* ]]
}

@test "ccg: /help is allowed but does not reset the cold clock" {
  _ccg_cold_state 250000 1000
  run _ccg_prompt "/help"
  [ "$status" -eq 0 ]
  [[ "$output" != *'"decision": "block"'* ]]
  run _ccg_prompt "carry on"
  [[ "$output" == *'"decision": "block"'* ]]
}

@test "webfetch guard reads an allowlist saved with a byte order mark" {
  mkdir -p "$HOME/.claude"
  printf '\xef\xbb\xbfexample.com\n' > "$HOME/.claude/webfetch-allow.txt"
  run bash -c "echo '{\"tool_name\":\"WebFetch\",\"tool_input\":{\"url\":\"https://example.com/a\",\"prompt\":\"p\"}}' | python3 '$HOOKS/webfetch-guard.py'"
  [ "$status" -eq 0 ]
  [[ "$output" != *'"updatedInput"'* ]]
}

@test "ccg reads a config.json saved with a byte order mark" {
  mkdir -p "$HOME/.claude/cache-guard"
  printf '\xef\xbb\xbf{"min_context_tokens_to_block": 999999999}' > "$HOME/.claude/cache-guard/config.json"
  _ccg_cold_state 250000 1000
  run _ccg_prompt "carry on"
  [ "$status" -eq 0 ]
  [[ "$output" != *'"decision": "block"'* ]]
}
