#!/usr/bin/env python3
"""How full this session's context is: a status line and a warning hook.

    python3 ~/.claude/hooks/context-meter.py statusline   (settings "statusLine")
    python3 ~/.claude/hooks/context-meter.py prompt       (hook: UserPromptSubmit)

Every turn re-sends the whole conversation, so a session's cost grows with its
context, not with the length of your message. A long session that drifts from
task to task can cost more than a hundred short ones.

statusline: prints one line, for example
    Opus 5.5 | context 172k of 400k (43%) | my-project
The size is the last reply's input, cache read and cache write tokens. The
"of" figure is autoCompactWindow from settings.json (where Claude Code will
compact the conversation, never shown above MAX_COMPACT_WINDOW, 600000, the
most Groundcrew allows), else the model's window, else left out.

prompt: once the context passes GROUNDCREW_CONTEXT_WARN tokens (300000 by
default, or three quarters of a lower autoCompactWindow), shows you one line suggesting /clear for a new task or /compact to
carry on, and tells Claude the same. It warns again only after another
GROUNDCREW_CONTEXT_STEP tokens (50000), so it is a nudge, not a nag. Per-session
state is in ~/.claude/context-meter/.

Python standard library only, no network, no model call. Both modes fail open:
any error prints nothing (or a bare status line) and exits 0.
"""
from __future__ import annotations

import json
import os
import re
import sys
import time
from pathlib import Path

# Read the transcript's tail; if the newest reply is bigger than that (a large
# tool call), widen once so its usage line is not missed.
TAIL_BYTES = (512 * 1024, 16 * 1024 * 1024)
STATE_DAYS = 14
# Groundcrew's ceiling for autoCompactWindow; claude-kit lowers a higher value.
MAX_COMPACT_WINDOW = 600_000
WARN_TOKENS = 300_000


def claude_dir() -> Path:
    return Path(
        os.environ.get("GROUNDCREW_CLAUDE_DIR")
        or os.environ.get("CLAUDE_CONFIG_DIR")
        or Path.home() / ".claude"
    )


def env_int(name: str, default: int) -> int:
    try:
        value = int(os.environ.get(name, ""))
    except ValueError:
        return default
    return value if value > 0 else default


def num(value: object) -> int:
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        return 0
    return int(value)


def usage_size(usage: object) -> int:
    """Tokens of context one reply was sent with."""
    if not isinstance(usage, dict):
        return 0
    return (
        num(usage.get("input_tokens"))
        + num(usage.get("cache_read_input_tokens"))
        + num(usage.get("cache_creation_input_tokens"))
    )


def last_context(transcript: object) -> int:
    """Context size of the newest main-thread reply in a transcript, or 0."""
    if not isinstance(transcript, str) or not transcript:
        return 0
    path = Path(transcript).expanduser()
    for tail_bytes in TAIL_BYTES:
        try:
            with open(path, "rb") as fh:
                fh.seek(0, os.SEEK_END)
                size = fh.tell()
                fh.seek(max(0, size - tail_bytes))
                tail = fh.read().decode("utf-8", errors="replace")
        except OSError:
            return 0
        found = newest_usage(tail)
        if found or size <= tail_bytes:
            return found
    return 0


def newest_usage(tail: str) -> int:
    for line in reversed(tail.splitlines()):
        if '"usage"' not in line:
            continue
        try:
            record = json.loads(line)
        except ValueError:
            continue  # the first line of the tail may be cut part way
        if not isinstance(record, dict) or record.get("type") != "assistant":
            continue
        if record.get("isSidechain"):
            continue
        message = record.get("message")
        if isinstance(message, dict):
            size = usage_size(message.get("usage"))
            if size:
                return size
    return 0


def compact_window() -> int:
    try:
        data = json.loads((claude_dir() / "settings.json").read_text(encoding="utf-8-sig"))
    except (OSError, ValueError):
        return 0
    if not isinstance(data, dict) or data.get("autoCompactEnabled") is False:
        return 0
    return min(num(data.get("autoCompactWindow")), MAX_COMPACT_WINDOW)


def default_warn_threshold() -> int:
    """300000, or three quarters of a lower autoCompactWindow the user chose.

    Claude Code compacts at the window, so a warning line above it would never
    be reached. 400000 and 600000 both give 300000.
    """
    window = compact_window()
    if 0 < window < 400_000:
        return window * 3 // 4
    return WARN_TOKENS


def short(n: int) -> str:
    if n >= 1_000_000:
        return f"{n / 1_000_000:.1f}M".replace(".0M", "M")
    if n >= 1000:
        return f"{round(n / 1000)}k"
    return str(n)


def model_name(payload: dict) -> str:
    model = payload.get("model")
    if isinstance(model, dict):
        for key in ("display_name", "id"):
            if isinstance(model.get(key), str) and model[key]:
                return model[key]
    return "?"


def statusline(payload: dict) -> str:
    parts = [model_name(payload)]
    window = payload.get("context_window") if isinstance(payload.get("context_window"), dict) else {}
    size = usage_size(window.get("current_usage")) or last_context(payload.get("transcript_path"))
    limit = compact_window() or num(window.get("context_window_size"))
    if size and limit:
        parts.append(f"context {short(size)} of {short(limit)} ({min(999, round(100 * size / limit))}%)")
    elif size:
        parts.append(f"context {short(size)}")
    workspace = payload.get("workspace") if isinstance(payload.get("workspace"), dict) else {}
    cwd = workspace.get("current_dir") or payload.get("cwd")
    if isinstance(cwd, str) and cwd:
        parts.append(Path(cwd).name or cwd)
    return " | ".join(parts)


def state_file(session: str) -> Path:
    safe = re.sub(r"[^A-Za-z0-9_.-]", "_", session)[:100] or "unknown"
    return claude_dir() / "context-meter" / f"{safe}.json"


def prune(folder: Path) -> None:
    cutoff = time.time() - STATE_DAYS * 86400
    try:
        for f in folder.glob("*.json"):
            if f.stat().st_mtime < cutoff:
                f.unlink()
    except OSError:
        pass


def prompt_warning(payload: dict) -> dict | None:
    if payload.get("hook_event_name") not in (None, "UserPromptSubmit"):
        return None
    threshold = env_int("GROUNDCREW_CONTEXT_WARN", default_warn_threshold())
    step = env_int("GROUNDCREW_CONTEXT_STEP", 50000)
    size = last_context(payload.get("transcript_path"))
    session = str(payload.get("session_id") or "unknown")
    path = state_file(session)
    if size < threshold:
        # Below the line again (after /compact, say): forget the bands
        # already warned about, so growing back past it warns again.
        try:
            path.unlink()
        except OSError:
            pass
        return None
    band = (size - threshold) // step
    try:
        last = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        last = {}
    last = last if isinstance(last, dict) else {}
    last_band, last_size = last.get("band", -1), last.get("size", 0)
    shrank = isinstance(last_size, int) and size < last_size
    warn = not (isinstance(last_band, int) and band <= last_band)
    if warn or shrank:
        # A shrink that stays above the line (a compaction) lowers the band
        # without a warning, so the next band up warns again.
        try:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(json.dumps({"band": band, "size": size}) + "\n", encoding="utf-8")
            prune(path.parent)
        except OSError:
            pass
    if not warn:
        return None
    note = (
        f"This session's context is about {short(size)} tokens, and every message "
        "re-sends all of it. New task? Type /clear first. Same task? /compact keeps "
        "a summary and drops the rest."
    )
    return {
        "systemMessage": note,
        "hookSpecificOutput": {
            "hookEventName": "UserPromptSubmit",
            "additionalContext": (
                f"Context meter (groundcrew): this session's context is about {short(size)} "
                "tokens. If the user's message starts a task unrelated to the work so far, "
                "say in one line that a fresh session (/clear) would be much cheaper, then "
                "answer it. Otherwise say nothing about this."
            ),
        },
    }


def main(argv: list[str]) -> int:
    mode = argv[1] if len(argv) > 1 else ""
    try:
        payload = json.load(sys.stdin)
    except (ValueError, OSError):
        payload = {}
    if not isinstance(payload, dict):
        payload = {}
    if mode == "statusline":
        try:
            print(statusline(payload))
        except Exception:  # noqa: BLE001 - a status line must always print something
            print(model_name(payload))
        return 0
    if mode == "prompt":
        out = prompt_warning(payload)
        if out:
            json.dump(out, sys.stdout)
        return 0
    print("usage: context-meter.py statusline | prompt", file=sys.stderr)
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv))
    except Exception:  # noqa: BLE001 - a hook must never block a session
        sys.exit(0)
