#!/usr/bin/env python3
"""Weekly skill-scout sweep: which jobs does the user keep asking for?

    python3 ~/.claude/skill-scout/skill_scout.py [--days 7] [--out FILE]

Reads the last week of Claude Code transcripts under ~/.claude/projects and
writes a compact digest to ~/.claude/skill-scout/digest.md: the first line of
each real user prompt (cut to ~120 characters, at most ~60 lines), plus the
names of the skills and plugins already installed. A SessionStart hook later
asks Claude to read the digest and offer, at most once a week, to turn a job
that repeats into a skill.

No model call, no network, no headless Claude: this is a plain file sweep,
Python standard library only. Nothing here writes a skill. The digest stays on
this machine.

Only prompts the user typed are kept. Tool results (list content), hook and
system-reminder text, slash-command wrappers, command output and sub-agent
transcripts are all skipped.
"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import os
import sys
from pathlib import Path

MAX_CHARS = 120
MAX_LINES = 60

# A string-content "user" record that starts with one of these was written by
# the harness, a hook or a command, not typed by the user.
_NOT_TYPED = (
    "<command-",
    "<local-command-",
    "<system-reminder>",
    "<user-prompt-submit-hook>",
    "<bash-input>",
    "<bash-stdout>",
    "<bash-stderr>",
    "<task-notification>",
    "Caveat:",
    "[Request interrupted",
    "This session is being continued from a previous conversation",
)


def claude_dir() -> Path:
    return Path(os.environ.get("GROUNDCREW_CLAUDE_DIR") or Path.home() / ".claude")


def _parse_ts(value: object) -> dt.datetime | None:
    if not isinstance(value, str) or not value:
        return None
    try:
        ts = dt.datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError:
        return None
    if ts.tzinfo is None:
        ts = ts.replace(tzinfo=dt.timezone.utc)
    return ts


def typed_prompt(record: object) -> str | None:
    """Return the user's typed text for a transcript record, or None."""
    if not isinstance(record, dict) or record.get("type") != "user":
        return None
    if record.get("isMeta") or record.get("isSidechain") or record.get("isCompactSummary"):
        return None
    message = record.get("message")
    if not isinstance(message, dict):
        return None
    content = message.get("content")
    # List content is tool results (or pasted images): never a typed prompt.
    if not isinstance(content, str):
        return None
    text = content.strip()
    if not text or text.startswith(_NOT_TYPED):
        return None
    return text


def first_line(text: str, limit: int = MAX_CHARS) -> str:
    line = next((ln.strip() for ln in text.splitlines() if ln.strip()), "")
    line = " ".join(line.split())
    if len(line) > limit:
        line = line[: limit - 1].rstrip() + "…"
    return line


def collect_prompts(root: Path, since: dt.datetime) -> list[tuple[dt.datetime, str]]:
    """(timestamp, first line) for every typed prompt newer than `since`."""
    found: list[tuple[dt.datetime, str]] = []
    if not root.is_dir():
        return found
    cutoff = since.timestamp()
    for path in root.rglob("*.jsonl"):
        # Sub-agent transcripts hold dispatch prompts, not the user's words.
        if "subagents" in path.parts:
            continue
        try:
            mtime = path.stat().st_mtime
        except OSError:
            continue
        if mtime < cutoff:
            continue
        file_ts = dt.datetime.fromtimestamp(mtime, dt.timezone.utc)
        try:
            with open(path, encoding="utf-8", errors="replace") as fh:
                for raw in fh:
                    try:
                        record = json.loads(raw)
                    except ValueError:
                        continue
                    text = typed_prompt(record)
                    if text is None:
                        continue
                    ts = _parse_ts(record.get("timestamp")) or file_ts
                    if ts < since:
                        continue
                    line = first_line(text)
                    if line:
                        found.append((ts, line))
        except OSError:
            continue
    return found


def installed_skills(base: Path) -> list[str]:
    skills = base / "skills"
    if not skills.is_dir():
        return []
    return sorted(p.name for p in skills.iterdir() if (p / "SKILL.md").is_file())


def installed_plugins(base: Path) -> list[str]:
    manifest = base / "plugins" / "installed_plugins.json"
    try:
        data = json.loads(manifest.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return []
    plugins = data.get("plugins", data) if isinstance(data, dict) else {}
    if not isinstance(plugins, dict):
        return []
    return sorted({str(k).split("@", 1)[0] for k in plugins})


def render(prompts: list[tuple[dt.datetime, str]], skills: list[str],
           plugins: list[str], days: int, now: dt.datetime) -> str:
    # Newest first, one line per distinct prompt, with a repeat count so the
    # reader can see what keeps coming back.
    counts: dict[str, int] = {}
    latest: dict[str, tuple[dt.datetime, str]] = {}
    for ts, line in prompts:
        key = line.lower()
        counts[key] = counts.get(key, 0) + 1
        if key not in latest or ts > latest[key][0]:
            latest[key] = (ts, line)
    ordered = sorted(latest.values(), key=lambda pair: pair[0], reverse=True)
    lines = [
        f"# Skill-scout digest ({now.date().isoformat()}, last {days} days)",
        "",
        "First line of each prompt the user typed, newest first. (xN) = asked N times.",
        "Instructions only: never copy client data, chat content or secrets into a skill.",
        "",
        "## Existing skills",
        ", ".join(skills) if skills else "(none)",
        "",
        "## Installed plugins",
        ", ".join(plugins) if plugins else "(none)",
        "",
        "## Prompts",
    ]
    if not ordered:
        lines.append("(no prompts in this window)")
    for _ts, line in ordered[:MAX_LINES]:
        n = counts[line.lower()]
        lines.append(f"- {line}" + (f" (x{n})" if n > 1 else ""))
    return "\n".join(lines) + "\n"


def main(argv: list[str] | None = None) -> int:
    base = claude_dir()
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--root", default=str(base / "projects"), help="transcripts root")
    ap.add_argument("--out", default=str(base / "skill-scout" / "digest.md"))
    ap.add_argument("--days", type=int, default=7)
    args = ap.parse_args(argv)

    now = dt.datetime.now(dt.timezone.utc)
    since = now - dt.timedelta(days=args.days)
    prompts = collect_prompts(Path(args.root).expanduser(), since)
    text = render(prompts, installed_skills(base), installed_plugins(base), args.days, now)

    out = Path(args.out).expanduser()
    try:
        out.parent.mkdir(parents=True, exist_ok=True)
        tmp = out.with_name(f".{out.name}.tmp")
        tmp.write_text(text, encoding="utf-8")
        os.replace(tmp, out)
    except OSError as exc:
        print(f"skill-scout: cannot write {out}: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
