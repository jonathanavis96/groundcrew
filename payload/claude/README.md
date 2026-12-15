# claude-kit — the `~/.claude` layer

Groundcrew's core install gives you the toolchain. This is the layer above it:
the configuration that decides how your agent *behaves* — sub-agents, working
agreements, hooks, skills, and the memory conventions that stop your notes
turning into a junk drawer.

Install it with:

```bash
bash install.sh --module claude-kit
```

Everything lands under `~/.claude`. Nothing is overwritten: an existing file is
backed up to a timestamped sibling first, and `settings.json` is never touched
by the module at all — it prints the keys for you to merge.

## What is in here

| Path | What it is |
|---|---|
| `CLAUDE.md` | Working agreements: scope, safety, verification, web research, and the **delegation ladder** — which agent tier to use and when to move up. Also the memory-file conventions. |
| `agents/` | `scout-find`, `scout`, `worker`, `Explore`, `fable` — the tiers the ladder refers to. |
| `references/on-demand.md` | A **blank template**. The discipline it teaches: keep session-start context lean, put each recipe under a trigger heading here, leave a one-line pointer in `CLAUDE.md`, and read it only when its trigger fires. |
| `settings-additions.json` | Keys to **merge** into your `settings.json`, with the reasoning for each. |
| `hooks/webfetch-guard.py` | Rewrites `WebFetch` prompts into extraction-only requests, so figures come back verbatim and *your* model does the reasoning. |
| `hooks/session-context.py` | Injects a markdown file as session context. Replaces the usual `jq` one-liner, so the same hook works on Windows. |
| `hooks/workspace-root.py` | `SessionStart` (startup). If a session opened outside `~/Claude` (home folder, `/`, Desktop, Downloads, System32), tells Claude to say so in one line and work under `~/Claude`. Silent inside it; one gentle line at most for a git repo opened elsewhere on purpose. |
| `hooks/context-meter.py` | Two jobs, stdlib only. `statusline`: the status line, for example `Opus 5.5 \| context 172k of 400k (43%) \| my-project`. `prompt` (`UserPromptSubmit`): once a session's context passes 300k tokens (three quarters of your `autoCompactWindow` if you set one below 400000), one line suggesting `/clear` for a new task or `/compact` to carry on, repeated only every further 50k. |
| `hooks/weekly-offers.py` | `SessionStart` (startup), once per week: asks Claude to offer at most three repeated jobs as skills (from the skill-scout digest), and to point at this week's usage report. State in `skill-scout/state.json`. Re-runs a stale sweep itself, so a missed schedule does not matter. |
| `skill-scout/skill_scout.py` | Monday 08:00 sweep, stdlib only, no model call: the first line of each prompt you typed in the last 7 days (≤120 chars, ≤60 lines) plus your installed skills and plugins, written to `skill-scout/digest.md`. Nothing leaves the machine; nothing is written to `skills/` without your yes. |
| `usage-review/weekly.sh` | Monday 08:30: runs [claude-code-friction-audit](https://github.com/jonathanavis96/claude-code-friction-audit) (pinned to `30c94cd`, cloned into `tools/`) over your transcripts into `~/Claude/usage-review/`, then `summarize.py` writes `latest.md`, a plain-English page of under 15 lines linking the HTML report. |
| `workspace/` | Seeded into `~/Claude` once: a `CLAUDE.md` that imports an `AGENTS.md` describing the folder as a container of independent projects. An existing file there is never replaced. |
| `hooks/caveman-autostart.sh` / `.ps1` | Opt-in. Auto-loads the `caveman` reply style at session start. Two twins so it is never a silent no-op. |
| `cache-guard/` | Deterministic session handoff + a guard that stops you re-warming a huge stale context after the prompt cache goes cold. Python stdlib only, no network calls. |
| `skills/caveman/` | Opt-in. A compressed reply style. |
| `skills/full-auto/` | Opt-in. The working contract for "I've approved this, I'm stepping away." |
| `skills/ship-to-main/` | Opt-in. Branch → commit → PR → review gate → merge. **Inert until `RULES.md` is filled in** — the gate is a named slot, not a named tool. |
| `vault/` | Optional Obsidian tier: MCP config template, starter agent rules, the baseline-aware linter and its `Stop` gate, and the wikilink/memory guards. `vault/wsl/` holds the WSL2 → Windows Obsidian bridge (wrapper + TCP forwarder); the plugin must bind `0.0.0.0` and the firewall must allow 27124, as the wrapper's header explains. |

## Plugins

Eleven plugins from the official `claude-plugins-official` marketplace:
`claude-md-management`, `code-review`, `code-simplifier`, `commit-commands`,
`context7`, `feature-dev`, `frontend-design`, `security-guidance`,
`session-report`, `skill-creator`, `superpowers`. `skill-creator` is what Claude
uses to write a skill when you say yes to one.

## Weekly jobs and the `~/Claude` root

- **Schedule.** Linux and WSL: one crontab block between
  `# >>> groundcrew weekly >>>` markers, replaced (never duplicated) on re-run.
  macOS: LaunchAgents `com.groundcrew.skill-scout` and
  `com.groundcrew.usage-review` in `~/Library/LaunchAgents`. Native Windows:
  two Scheduled Tasks with "run as soon as possible after a missed start"
  (see the main README). WSL only runs cron while the distro is up and the
  cron service is started (`sudo service cron start`); the session hook
  catches up a missed skill sweep either way, and starts a missed usage
  review in the background (at most once a day; the report is announced at
  the next session start).
- **Skill offers.** Claude offers a skill at the end of a reply when a job
  looks repeatable, and once a week from the digest. Nothing is written until
  you say yes. A no is recorded in `skill-scout/declined.txt` for a week.
- **Usage review.** Your first session on or after Monday morning tells you in
  one line that `~/Claude/usage-review/latest.md` is ready and offers to go
  through it.
- **Starting folder.** The terminal: a `claude()` shell function (marker block
  in `~/.bashrc`, and `~/.zshrc` on macOS) starts Claude in `~/Claude` when you
  run it from your home folder. The desktop app has no setting for a default
  local folder; pick `~/Claude` with the project folder control, or save it as
  a local environment in the environment selector.

## Keeping usage down

Every message re-sends the whole conversation, so what a session costs grows
with how long it has run, not with how much you type. The settings above do
what can be done automatically (Opus at medium effort by default, the status
line, the 300k warning, compacting at 400k, the cache guard). Five habits do
the rest:

1. **One task per session.** Type `/clear` before starting something unrelated.
2. **Watch the status line.** Past about half the compact window, `/compact`
   if you are still on the same task, `/clear` if you are not.
3. **Do not pick a big session back up after an hour away.** The prompt cache
   has gone cold, so the next message pays for the whole context again; the
   cache guard stops it and offers a handoff. Start fresh with the handoff.
4. **Ask for more effort only when stuck.** `/effort high` or a bigger model
   for the hard part, then back to the default.
5. **Let the helper agents do lookups.** Searches and file reads in a
   `scout-find` or `Explore` agent stay out of your main session's context.

The Monday usage report (`~/Claude/usage-review/latest.md`) shows whether the
habits are working.

## Things worth knowing before you install

- **Auto memory is turned on** (`autoMemoryEnabled: true`). It is already the
  Claude Code default; the key keeps it on across all your projects. Set it to
  `false`, or use the `/memory` toggle, to turn it off.

- **The default model is Opus at medium effort** (`model`, `effortLevel`).
  Switch with `/model` or `/effort` in a session; change the keys to change
  the default.
- **`autoCompactWindow` is set to 400000 tokens**, which compacts noticeably
  earlier than the model default. That is a deliberate cost trade, explained in
  `settings-additions.json`. 600000 is the maximum: an install or upgrade that
  finds a higher value in an existing `settings.json` lowers it to 600000 (and
  says so), and a lower value you set is kept. Raise it up to 600000, or delete
  it, if it does not suit you.
- **`skipDangerousModePermissionPrompt` is deliberately NOT set.** It removes the
  confirmation before entering bypass-permissions mode. It grants no capability
  you do not already have; it only removes a check. Leave it at stock.
- **The vault tier needs two manual steps** no agent can do for you: installing
  the Obsidian desktop app, and enabling its **Local REST API** community plugin
  to get an API key.
- **The vault rules are a starter, not a standard.** They describe one person's
  note model, with the reasoning attached so you can tell taste from mechanism.
  Reshape them. The part worth keeping is the lint baseline, which is what makes
  *any* set of rules adoptable on a vault that already has a thousand notes.
