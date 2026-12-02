#!/usr/bin/env bash
# Monday usage review: run the pinned claude-code-friction-audit over this
# machine's Claude Code transcripts and write a plain-English summary.
#
#   bash ~/.claude/usage-review/weekly.sh                 # audit + summary
#   bash ~/.claude/usage-review/weekly.sh --install-only  # fetch the tool only
#
# Output lands in ~/Claude/usage-review: the tool's snapshot-*.json and
# report-*.html, plus latest.md (under 15 lines) which a SessionStart hook
# points the user at in their first session of the week.
#
# The audit is local and Python-stdlib only; nothing leaves the machine. The
# only network access is the one-time clone of the tool, pinned to a commit so
# an upstream change never runs here unreviewed. Safe to run from cron: no
# prompts, non-zero exit on real failure.
set -euo pipefail

FRICTION_AUDIT_URL="${FRICTION_AUDIT_URL:-https://github.com/jonathanavis96/claude-code-friction-audit.git}"
FRICTION_AUDIT_PIN="30c94cd10e8ebf1badca1847008ba450ddead3f0"

CLAUDE_DIR="${GROUNDCREW_CLAUDE_DIR:-$HOME/.claude}"
TOOL_DIR="${FRICTION_AUDIT_DIR:-$CLAUDE_DIR/tools/claude-code-friction-audit}"
OUT_DIR="${GROUNDCREW_USAGE_REVIEW_DIR:-${GROUNDCREW_WORKSPACE_DIR:-$HOME/Claude}/usage-review}"
PY="${PYTHON:-python3}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Clone the tool and check out the pin. A no-op when it is already there.
ensure_tool() {
  if [[ -d "$TOOL_DIR/.git" ]]; then
    if [[ "$(git -C "$TOOL_DIR" rev-parse HEAD 2>/dev/null)" == "$FRICTION_AUDIT_PIN" ]]; then
      return 0
    fi
    git -C "$TOOL_DIR" fetch --quiet origin
  else
    mkdir -p "$(dirname "$TOOL_DIR")"
    git clone --quiet "$FRICTION_AUDIT_URL" "$TOOL_DIR"
  fi
  git -C "$TOOL_DIR" checkout --quiet "$FRICTION_AUDIT_PIN"
}

if [[ "${1:-}" == "--install-only" ]]; then
  ensure_tool
  exit 0
fi

ensure_tool
mkdir -p "$OUT_DIR"
# audit.sh cd's into its own directory, so every path handed to it is absolute.
PYTHON="$PY" bash "$TOOL_DIR/audit.sh" \
  --root "$CLAUDE_DIR/projects" --out-dir "$OUT_DIR" --quiet
"$PY" "$HERE/summarize.py" "$OUT_DIR"
