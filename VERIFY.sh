# shellcheck shell=bash
: "${GROUNDCREW_VERIFY_PROBE:=}"

_verify__present() {
  if [[ -n "$GROUNDCREW_VERIFY_PROBE" ]]; then "$GROUNDCREW_VERIFY_PROBE" "$1";
  else command -v "$1" >/dev/null 2>&1; fi
}

verify::tool() {
  if _verify__present "$1"; then log::ok "$1"; return 0
  else log::error "$1 missing"; return 1; fi
}

# claude-kit's weekly jobs and workspace root. Only checked once claude-kit is
# installed (its session-context hook is present). Missing files count as
# failures; the schedule, the friction audit fetch and the shell function
# depend on the host (cron, network, rc files), so they only warn.
verify::claude_kit() {
  local dest ws missing=0 f pin head
  dest="${GROUNDCREW_CLAUDE_DIR:-$HOME/.claude}"
  ws="${GROUNDCREW_WORKSPACE_DIR:-$HOME/Claude}"
  [[ -f "$dest/hooks/session-context.py" ]] || return 0
  log::step "Verifying claude-kit weekly jobs and workspace"
  for f in hooks/weekly-offers.py hooks/workspace-root.py hooks/context-meter.py \
           skill-scout/skill_scout.py usage-review/weekly.sh usage-review/summarize.py; do
    if [[ -f "$dest/$f" ]]; then log::ok "$f"
    else log::error "$dest/$f missing"; missing=$((missing+1)); fi
  done
  if [[ -f "$ws/CLAUDE.md" ]]; then log::ok "workspace root $ws"
  else log::error "workspace root $ws (or its CLAUDE.md) missing"; missing=$((missing+1)); fi

  pin="$(sed -n 's/^FRICTION_AUDIT_PIN="\(.*\)"$/\1/p' "$dest/usage-review/weekly.sh" 2>/dev/null)"
  head="$(git -C "$dest/tools/claude-code-friction-audit" rev-parse HEAD 2>/dev/null || true)"
  if [[ -n "$pin" && "$head" == "$pin" ]]; then log::ok "friction audit at its pinned commit"
  else log::warn "friction audit not fetched yet — weekly.sh fetches it on Monday"; fi

  if [[ -f "${GROUNDCREW_LAUNCHAGENTS_DIR:-$HOME/Library/LaunchAgents}/com.groundcrew.usage-review.plist" ]] \
     || { command -v crontab >/dev/null 2>&1 && crontab -l 2>/dev/null | grep -qF '# >>> groundcrew weekly >>>'; }; then
    log::ok "Monday schedule installed"
  else
    log::warn "no Monday schedule found — the session hook still catches up the skill sweep"
  fi
  return "$missing"
}

verify::run() {
  local tools=(git jq rg fd bat fzf uv pipx ruff pyright node shellcheck tmux sqlite3 graphify)
  local missing=0 t
  log::step "Verifying Groundcrew environment"
  for t in "${tools[@]}"; do verify::tool "$t" || missing=$((missing+1)); done
  verify::claude_kit || missing=$((missing+$?))
  if declare -F detect::in_windows_mount >/dev/null && detect::in_windows_mount; then
    log::warn "You are under /mnt/ — keep projects in your Linux home (~) for speed + permissions"
  fi
  if (( missing > 0 )); then
    log::error "VERIFY FAILED — $missing tool(s) missing"
    return 1
  fi
  log::ok "VERIFY PASSED — core environment ready"
  log::info "Remaining manual steps: authenticate your agent; enable Obsidian 'Local REST API' if you chose the vault."
  return 0
}

# Allow running directly: `bash VERIFY.sh`
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  # shellcheck source=lib/log.sh
  source "$(dirname "$0")/lib/log.sh"
  # shellcheck source=lib/detect.sh
  source "$(dirname "$0")/lib/detect.sh"
  # shellcheck source=core/path.sh
  source "$(dirname "$0")/core/path.sh"
  path::activate
  verify::run
fi
