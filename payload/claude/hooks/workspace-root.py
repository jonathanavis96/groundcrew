#!/usr/bin/env python3
"""SessionStart hook: steer a session that opened in the wrong folder.

    python3 ~/.claude/hooks/workspace-root.py      (matcher: startup)

All projects live under one root, ~/Claude (%USERPROFILE%\\Claude on Windows).
A session that starts somewhere else, such as the home folder, /, System32,
Desktop or Downloads, usually means the app or terminal opened in its default
folder rather than the user choosing one. In that case this adds context
asking Claude to say so in one line and to do the work under ~/Claude.

- cwd inside ~/Claude: silent.
- cwd inside a git repository elsewhere: the user most likely opened it on
  purpose, so at most one gentle line, never a block, and never a move.
- anything else: the full correction.

Fails open: any error injects nothing and exits 0.
"""
from __future__ import annotations

import json
import os
import sys
from pathlib import Path


def workspace_dir() -> Path:
    return Path(os.environ.get("GROUNDCREW_WORKSPACE_DIR") or Path.home() / "Claude")


def _norm(path: Path) -> str:
    return os.path.normcase(os.path.realpath(path))


def is_inside(child: Path, parent: Path) -> bool:
    c, p = _norm(child), _norm(parent)
    return c == p or c.startswith(p.rstrip(os.sep) + os.sep)


def in_git_repo(cwd: Path, home: Path) -> bool:
    """True if cwd (not the home folder itself) is inside a git checkout."""
    home_n = _norm(home)
    here = Path(os.path.realpath(cwd))
    while True:
        if _norm(here) == home_n:
            return False
        if (here / ".git").exists():
            return True
        if here.parent == here:
            return False
        here = here.parent


def _future_chats() -> str:
    if os.name == "nt":
        how = (
            "the Windows Terminal profile starts in that folder, "
            "and the `claude` PowerShell function switches there when started "
            "from the home folder"
        )
    else:
        how = (
            "the groundcrew `claude` shell function starts there when you run "
            "claude from your home folder"
        )
    return (
        f"For future chats: {how}. In the Claude desktop app, pick the folder "
        "once with the project folder control (or save it as a local "
        "environment) and new sessions can start from it."
    )


def correction(cwd: Path, root: Path) -> str:
    return (
        f"Workspace check (from groundcrew): this session started in {cwd}, "
        f"which is outside the workspace root {root}. Tell the user that in "
        f"one line. Do the work under {root}: use the existing project folder "
        f"there that fits the task, or create {root}/<project-name> for a new "
        "one, and use absolute paths. Do not touch other projects in "
        f"{root} unless asked, and do not move existing folders unless the "
        "user asks you to. " + _future_chats()
    )


def gentle(cwd: Path, root: Path) -> str:
    return (
        f"Workspace note (from groundcrew): this repository ({cwd}) is outside "
        f"the workspace root {root}. That is fine; work here as normal. Mention "
        "it in one short line at most, only if it is relevant, and only offer "
        f"to move it under {root} if the user asks about organising projects. "
        "Never move it unasked."
    )


def main() -> int:
    try:
        payload = json.load(sys.stdin)
    except (ValueError, OSError):
        payload = {}
    if not isinstance(payload, dict):
        payload = {}
    if payload.get("source") not in (None, "startup"):
        return 0

    root = workspace_dir()
    cwd = Path(payload.get("cwd") or os.getcwd())
    if is_inside(cwd, root):
        return 0
    if in_git_repo(cwd, Path.home()):
        text = gentle(cwd, root)
    else:
        text = correction(cwd, root)
    json.dump(
        {
            "hookSpecificOutput": {
                "hookEventName": "SessionStart",
                "additionalContext": text,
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
