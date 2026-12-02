#!/usr/bin/env python3
"""Write latest.md: a plain-English page about this week's usage report.

    python3 summarize.py ~/Claude/usage-review

Reads the newest snapshot-*.json the friction audit wrote in that folder and
writes latest.md next to it: the date, the path of the HTML report, and a few
findings in everyday words. Under 15 lines; the HTML report has the detail.

Every field is read defensively: a missing or reshaped key drops that line
rather than failing the run.
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

MAX_FINDINGS = 5


def _get(data: object, *keys: str) -> object:
    for key in keys:
        if not isinstance(data, dict):
            return None
        data = data.get(key)
    return data


def _num(value: object) -> float | None:
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        return None
    return float(value)


def findings(snap: dict) -> list[str]:
    out: list[str] = []

    sessions = _num(_get(snap, "corpus", "main_sessions"))
    projects = _num(_get(snap, "corpus", "projects"))
    if sessions is not None and projects is not None:
        out.append(f"You ran {int(sessions)} sessions across {int(projects)} projects.")

    main_share = _num(_get(snap, "token_burn", "main_thread_share"))
    if main_share is not None and _num(_get(snap, "token_burn", "total", "total")):
        out.append(
            f"{main_share:.0%} of your tokens were spent in the main chat rather "
            "than handed to cheaper helper agents."
        )

    denials = _num(_get(snap, "permission_friction", "real_denials"))
    if denials:
        out.append(f"You turned down {int(denials)} permission requests.")

    top = _get(snap, "reread_files", "top")
    if isinstance(top, list) and top and isinstance(top[0], dict):
        name, reads = top[0].get("name"), _num(top[0].get("reads"))
        if name and reads and reads >= 5:
            out.append(f"The file read most often was {name} ({int(reads)} times).")

    redelegated = _num(_get(snap, "redelegation", "instances"))
    if redelegated:
        out.append(
            f"Helper agents started their own helpers {int(redelegated)} times, "
            "which multiplies cost."
        )

    gaps = _get(snap, "skill_gaps", "gaps")
    if isinstance(gaps, list):
        missed = [
            str(g.get("skill"))
            for g in gaps
            if isinstance(g, dict) and _num(g.get("gap_sessions"))
        ]
        if missed:
            out.append("You asked for these skills but they did not start: " + ", ".join(missed[:3]) + ".")

    return out[:MAX_FINDINGS]


def main(argv: list[str]) -> int:
    if len(argv) < 2:
        print("usage: summarize.py <usage-review dir>", file=sys.stderr)
        return 2
    folder = Path(argv[1]).expanduser()
    snaps = sorted(folder.glob("snapshot-*.json"))
    if not snaps:
        print(f"summarize: no snapshot in {folder}", file=sys.stderr)
        return 1
    snap_path = snaps[-1]
    try:
        snap = json.loads(snap_path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:
        print(f"summarize: cannot read {snap_path}: {exc}", file=sys.stderr)
        return 1
    if not isinstance(snap, dict):
        return 1

    day = snap_path.stem[len("snapshot-"):]
    report = folder / f"report-{day}.html"
    lines = [f"# Usage review, {day}", ""]
    if report.is_file():
        lines.append(f"Full report: {report.resolve().as_uri()}")
    else:
        lines.append(f"Snapshot: {snap_path}")
    found = findings(snap)
    if found:
        lines += ["", "This week:"] + [f"- {f}" for f in found]
    lines += ["", "Ask Claude to go through the report with you."]

    out = folder / "latest.md"
    out.write_text("\n".join(lines) + "\n", encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
