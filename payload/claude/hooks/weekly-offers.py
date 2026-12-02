#!/usr/bin/env python3
"""SessionStart hook: the once-a-week skill offer and usage-report notice.

    python3 ~/.claude/hooks/weekly-offers.py      (matcher: startup)

In the first session of each ISO week it adds context asking Claude to:

1. read ~/.claude/skill-scout/digest.md, pick at most three jobs that repeat
   and have no skill yet, and offer them to the user in one short message.
   Nothing is written unless the user says yes.
2. tell the user in one line that this week's usage report is ready, if
   ~/Claude/usage-review/latest.md was written this week, and offer to go
   through it.

Each offer is recorded in ~/.claude/skill-scout/state.json so it appears once a
week, not once a session. If the digest is missing or older than seven days
(the Monday schedule did not run: laptop shut, cron not running in WSL), the
sweep is run here first; it is a local file read, no model call.

Fails open: any error injects nothing and exits 0.
"""
from __future__ import annotations

import datetime as dt
import json
import os
import subprocess
import sys
from pathlib import Path

try:
    import fcntl
except ImportError:  # native Windows: no flock; sessions there rarely start together
    fcntl = None

def claude_dir() -> Path:
    return Path(os.environ.get("GROUNDCREW_CLAUDE_DIR") or Path.home() / ".claude")


def workspace_dir() -> Path:
    return Path(os.environ.get("GROUNDCREW_WORKSPACE_DIR") or Path.home() / "Claude")


def now() -> dt.datetime:
    # GROUNDCREW_NOW (ISO date/time) pins "now" for tests.
    pinned = os.environ.get("GROUNDCREW_NOW")
    if pinned:
        return dt.datetime.fromisoformat(pinned).astimezone()
    return dt.datetime.now(dt.timezone.utc).astimezone()


def week_key(when: dt.datetime) -> str:
    year, week, _ = when.isocalendar()
    return f"{year}-W{week:02d}"


def week_start(when: dt.datetime) -> dt.datetime:
    monday = when.date() - dt.timedelta(days=when.weekday())
    return dt.datetime.combine(monday, dt.time.min, tzinfo=when.tzinfo)


def load_state(path: Path) -> dict:
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    return data if isinstance(data, dict) else {}


def save_state(path: Path, state: dict) -> None:
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps(state, indent=1) + "\n", encoding="utf-8")
    except OSError:
        pass


def mtime(path: Path) -> dt.datetime | None:
    try:
        return dt.datetime.fromtimestamp(path.stat().st_mtime, dt.timezone.utc).astimezone()
    except OSError:
        return None


def refresh_digest(base: Path, digest: Path, current: dt.datetime) -> None:
    # A digest from before this ISO week started belongs to last week's cycle,
    # even when it is under 7 days old (a Monday session before the 08:00
    # sweep), so rebuild it rather than spend this week's offer on stale data.
    written = mtime(digest)
    if written is not None and written >= week_start(current):
        return
    script = base / "skill-scout" / "skill_scout.py"
    if not script.is_file():
        return
    try:
        subprocess.run(
            [sys.executable, str(script), "--out", str(digest)],
            timeout=20,
            check=False,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
    except (OSError, subprocess.SubprocessError):
        pass


def catch_up_usage_review(base: Path, latest: Path, state: dict, current: dt.datetime) -> None:
    """Start a missed Monday usage review in the background.

    cron does not run jobs missed while the machine was off, so when this
    week's latest.md is missing, start weekly.sh detached. Its report is then
    announced at the next session start. At most one attempt a day. Windows
    is left to its Scheduled Task, which catches up on its own.
    """
    if os.name == "nt":
        return
    written = mtime(latest)
    if written is not None and written >= week_start(current):
        return
    today = current.date().isoformat()
    if state.get("usage_catchup_day") == today:
        return
    script = base / "usage-review" / "weekly.sh"
    if not script.is_file():
        return
    state["usage_catchup_day"] = today
    try:
        subprocess.Popen(
            ["bash", str(script)],
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
        )
    except OSError:
        pass


def skill_offer(digest: Path, declined: Path) -> str:
    return (
        "Weekly skill check (once a week, from groundcrew). Read "
        f"{digest}. Pick at most 3 jobs the user asked for more than once this "
        "week that no existing skill or plugin covers. Skip any job listed in "
        f"{declined} in the last 7 days. If there are none, say nothing about "
        "this. Otherwise, after answering the user's first message, add ONE "
        "short message listing them and asking: \"Would you like me to make a "
        "skill for any of these, so next time you can just ask for it by name?\" "
        "Write nothing unless the user says yes; then use the skill-creator "
        "plugin to write ~/.claude/skills/<short-name>/SKILL.md (instructions "
        "only: no client data, chat content or secrets; never overwrite an "
        "existing skill). If the user declines a job, append a line "
        f"'YYYY-MM-DD <job>' to {declined}."
    )


def usage_notice(latest: Path) -> str:
    return (
        "Weekly usage report (once a week, from groundcrew): this week's report "
        f"is ready at {latest}. Tell the user so in one line, with that path, "
        "and offer to go through it with them. Do not read it unless they say yes."
    )


def take_state_lock(scout: Path):
    """Hold an exclusive lock on the shared state for this hook run.

    Returns the open lock file (kept open until exit), None when locking is
    unavailable, or False when another session's hook holds it. Two sessions
    starting together would otherwise both read the old state and both make
    the weekly offer and launch the audit.
    """
    if fcntl is None:
        return None
    try:
        scout.mkdir(parents=True, exist_ok=True)
        fh = open(scout / "state.lock", "a")
    except OSError:
        return None
    try:
        fcntl.flock(fh, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        fh.close()
        return False
    return fh


def main() -> int:
    try:
        payload = json.load(sys.stdin)
    except (ValueError, OSError):
        payload = {}
    if isinstance(payload, dict) and payload.get("source") not in (None, "startup"):
        return 0

    base = claude_dir()
    scout = base / "skill-scout"
    digest = scout / "digest.md"
    state_path = scout / "state.json"
    lock = take_state_lock(scout)
    if lock is False:
        # Another session is making this week's offer right now.
        return 0
    current = now()
    this_week = week_key(current)
    state = load_state(state_path)
    parts: list[str] = []

    if state.get("skill_offer_week") != this_week:
        refresh_digest(base, digest, current)
        try:
            text = digest.read_text(encoding="utf-8")
        except (OSError, UnicodeDecodeError):
            text = ""
        if text:
            # An empty week is still "offered": nothing to ask about.
            if "(no prompts in this window)" not in text:
                parts.append(skill_offer(digest, scout / "declined.txt"))
            state["skill_offer_week"] = this_week

    latest = workspace_dir() / "usage-review" / "latest.md"
    written = mtime(latest)
    if (
        state.get("usage_report_week") != this_week
        and written is not None
        and written >= week_start(current)
    ):
        parts.append(usage_notice(latest))
        state["usage_report_week"] = this_week
    else:
        catch_up_usage_review(base, latest, state, current)

    save_state(state_path, state)
    if not parts:
        return 0
    json.dump(
        {
            "hookSpecificOutput": {
                "hookEventName": "SessionStart",
                "additionalContext": "\n\n".join(parts),
            }
        },
        sys.stdout,
    )
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception:  # noqa: BLE001 — a session-start hook must never block a session
        sys.exit(0)
