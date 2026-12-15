# Groundcrew

> The ground crew that gets your agent off the ground.

One command takes a fresh machine to a wired, multi-agent AI coding environment —
the tools *and* the practices that keep newcomers out of trouble. Runs on
**macOS** and **Linux** (and Windows via WSL2).

The easiest way to use it: **point your AI coding agent at this repo** and say
"set me up." Your agent follows the [Agent Protocol](#for-your-coding-agent)
below — installing the core toolchain, then asking you which optional extras you
want. Prefer to drive it yourself? The manual quick start is right here.

---

# For humans

## Prerequisites

- **macOS**, a **Linux** box (Ubuntu 22.04 / 24.04), or **Windows 11 + WSL2**.
  - No WSL yet? In an **admin** PowerShell run `wsl --install`, reboot, open the
    new "Ubuntu" app, and finish its first-run setup.
  - On **macOS** you need [Homebrew](https://brew.sh) (`brew`). If it's missing,
    install it first — or let your agent do it.
- `sudo` rights (Linux) and an internet connection. Everything else is installed
  for you.

## Quick start

```bash
git clone https://github.com/jonathanavis96/groundcrew.git
cd groundcrew
bash install.sh --core-only    # core toolchain (macOS or Linux)
bash VERIFY.sh                 # confirm everything landed
```

Then open a new shell (or `source ~/.bashrc` / `~/.zshrc`) so the new tools are
on your PATH.

- **Preview first, change nothing:** `bash install.sh --core-only --dry-run`
- **Safe to re-run:** every step is guarded and skips work already done.

## What the core install gives you

| Group | Tools |
|---|---|
| Base | git, gh, jq, sqlite, ripgrep, fd, bat, fzf, tmux, shellcheck, wget (+ build tools) |
| Python | python3 + pipx + [uv](https://docs.astral.sh/uv/), ruff, pyright |
| Node | Node 20 via [nvm](https://github.com/nvm-sh/nvm) (never `sudo npm -g`) |
| Graph | [graphify](https://pypi.org/project/graphifyy/) — a code knowledge-graph (+ MCP server) |
| Shell | PATH wiring into `~/.bashrc` (and `~/.zshrc` on macOS) |

`VERIFY.sh` then checks each required tool is present and fails loudly if not.

## Optional modules

Add any of these after the core install with `bash install.sh --module <name>`:

| Module | What it is | Pro | Con |
|---|---|---|---|
| `claude-kit` | The Claude Code CLI, 11 curated official plugins (incl. superpowers and skill-creator), and the `~/.claude` config layer: sub-agents, working agreements, a delegation ladder, hooks, cache-guard, auto memory on, a `~/Claude` folder for all your projects, weekly skill offers and a Monday usage report, a status line showing the model and how full the context is, and a warning when a session gets big | Your agent knows which model tier to use, verifies before claiming done, stops re-warming stale context, works in the right folder, and offers to turn jobs you repeat into skills | Opinionated; an existing `settings.json` is never edited for you, so you merge a few keys by hand - a fresh host with none gets one written outright. Adds a crontab entry (LaunchAgents on macOS) and a `claude` shell function |
| `vault` | A starter Obsidian notes vault | Persistent notes/memory your agent can use across sessions | It's a starter template; full use wants the Obsidian app + its Local REST API plugin |
| `playwright` | Headless browser + Chromium | Your agent can drive a real browser — scrape, test, screenshot | ~300 MB browser download |
| `docker` | Container runtime | Run containerised apps, databases, and tools in isolation | Heavy; on macOS it's Docker Desktop (GUI + licensing), on Linux needs a re-login to use without `sudo` |
| `media` | ffmpeg + rembg | Convert/transcode audio & video; one-command image background removal | rembg pulls a ~200 MB ML model on first use |

## Upgrading an existing install

Pull the repo and re-run `bash install.sh --module claude-kit` (delete
`~/.groundcrew/state/optional-claude-kit` first so the module runs again).
Every step skips work already done and backs up files it replaces.

- **`mattpocock-skills` is no longer part of the plugin set** (`skill-creator`
  replaced it). The installer never removes plugins, so if you have it and want
  it gone: `claude plugin uninstall mattpocock-skills@claude-plugins-official`

---

# For your coding agent

**You are an AI coding agent and your human pointed you at this repo to set up
their environment. Follow this protocol. Explain each step in plain language as
you go — your human may be new to all of this.**

1. **Check the OS.** Run `uname -s`. `Darwin` = macOS, `Linux` = Linux. On macOS,
   verify Homebrew: `command -v brew`; if absent, install it from https://brew.sh
   (or ask the user first). If you're on Windows without WSL, recommend WSL2
   (`wsl --install`, then re-run you from inside Ubuntu). If the user would
   rather stay on native Windows, follow
   [Native Windows (no WSL)](#native-windows-no-wsl) below instead of steps 3–6.

2. **Get the repo** (if not already local):
   `git clone https://github.com/jonathanavis96/groundcrew.git && cd groundcrew`

3. **Install the core toolchain and verify:**
   ```bash
   bash install.sh --core-only
   bash VERIFY.sh
   ```
   Report the result. If `VERIFY` fails, show the user the failing line — don't
   paper over it. The install is idempotent, so it's safe to re-run.

4. **Offer the optional modules — one at a time.** For each module in the table
   under "Optional modules" above, tell the user its **What / Pro / Con** and ask
   whether they want it. Use your own interactive question UI (e.g. a yes/no per
   module); don't assume. Keep it short and honest — the Con matters.

5. **Install the picks.** For each module the user said yes to:
   `bash install.sh --module <name>` (one of: `claude-kit`, `vault`,
   `playwright`, `docker`, `media`). Report success/failure per module; a failure in one does not block
   the others.

6. **Re-verify and summarize.** Run `bash VERIFY.sh` again, then give the user a
   short summary: what's installed, anything that needs a new shell or re-login
   (Docker on Linux; PATH changes), and what they can do next.

## Native Windows (no WSL)

`install.sh` is bash, so on native Windows you, the agent, do the Windows
equivalent of each claude-kit step by hand, in PowerShell. Paths below use
`$env:USERPROFILE` (`%USERPROFILE%`). Explain each step to the user as you go,
and never overwrite a file without first copying it to
`<name>.bak-<yyyyMMdd-HHmmss>`.

1. **Tools.** `winget install Git.Git Python.Python.3.12 OpenJS.NodeJS.LTS`,
   then open a new PowerShell. Find the Python command: use `python` if
   `python --version` works, else `py -3`. Call it `<py>` below. Install the
   CLI: `npm install -g @anthropic-ai/claude-code`.
2. **Plugins.** `claude plugin marketplace add anthropics/claude-plugins-official`,
   then `claude plugin install <name>@claude-plugins-official` for each of:
   claude-md-management, code-review, code-simplifier, commit-commands,
   context7, feature-dev, frontend-design, security-guidance, session-report,
   skill-creator, superpowers. Skip any `claude plugin list` already shows.
3. **The `~/.claude` layer.** Copy from `payload\claude` into
   `$env:USERPROFILE\.claude`, keeping the layout: `agents\*.md`, `CLAUDE.md`,
   `README.md` (as `claude-kit-README.md`), `references\on-demand.md`,
   `hooks\webfetch-guard.py`, `hooks\session-context.py`,
   `hooks\workspace-root.py`, `hooks\weekly-offers.py`, `hooks\context-meter.py`,
   `skill-scout\skill_scout.py`, `usage-review\summarize.py`,
   `cache-guard\scripts\ccg.py`, and `cache-guard\config\config.json.example`
   as `cache-guard\config.json` (only if absent).
4. **settings.json.** If `$env:USERPROFILE\.claude\settings.json` does not
   exist, copy `settings-additions.json` there. If it does, back it up and merge
   the keys from `settings-additions.json` by hand, including
   `"autoMemoryEnabled": true` and the `SessionStart` entry with matcher
   `startup`, the `statusLine` block, `model` and `effortLevel` (keep the
   user's own `model` if their plan has no Opus or they chose one). Set
   `autoCompactWindow` to 400000 unless the user already has a lower value
   (keep it); a value above 600000 is lowered to 600000, and say so. In every hook
   command, and in the `statusLine` command, replace `python3` with `<py>` and
   `~/.claude/...` with the absolute path written with forward slashes, e.g.
   `py -3 C:/Users/<name>/.claude/hooks/weekly-offers.py`.
5. **The `Claude` folder.** `New-Item -ItemType Directory -Force "$env:USERPROFILE\Claude"`.
   Copy `payload\claude\workspace\CLAUDE.md` and `AGENTS.md` into it only if
   `Test-Path` says each is absent. Never replace the user's own.
6. **The usage-review tool**, pinned (skip when `git -C <dir> rev-parse HEAD`
   already prints the pin):
   ```powershell
   $tool = "$env:USERPROFILE\.claude\tools\claude-code-friction-audit"
   git clone https://github.com/jonathanavis96/claude-code-friction-audit.git $tool
   git -C $tool checkout 30c94cd10e8ebf1badca1847008ba450ddead3f0
   ```
   Then write `$env:USERPROFILE\.claude\usage-review\weekly.ps1` (replace
   `py -3` with `<py>`):
   ```powershell
   $ErrorActionPreference = 'Stop'
   $pin  = '30c94cd10e8ebf1badca1847008ba450ddead3f0'
   $tool = "$env:USERPROFILE\.claude\tools\claude-code-friction-audit"
   $out  = "$env:USERPROFILE\Claude\usage-review"
   if (-not (Test-Path "$tool\.git")) { git clone --quiet https://github.com/jonathanavis96/claude-code-friction-audit.git $tool }
   if ((git -C $tool rev-parse HEAD) -ne $pin) { git -C $tool fetch --quiet origin; git -C $tool checkout --quiet $pin }
   New-Item -ItemType Directory -Force $out | Out-Null
   Push-Location $tool
   try { py -3 -m friction_audit.cli --root "$env:USERPROFILE\.claude\projects" --out-dir $out --quiet }
   finally { Pop-Location }
   py -3 "$env:USERPROFILE\.claude\usage-review\summarize.py" $out
   ```
   Run it once to check it writes `$env:USERPROFILE\Claude\usage-review\latest.md`.
7. **Monday schedule.** Two Scheduled Tasks. `-StartWhenAvailable` is "run task
   as soon as possible after a scheduled start is missed"; `-Force` replaces an
   existing task, so re-running this never duplicates it. Use the full path
   from `(Get-Command py).Source` (or `python`) and drop `-3` for `python`:
   ```powershell
   $py  = (Get-Command py).Source
   $set = New-ScheduledTaskSettingsSet -StartWhenAvailable
   Register-ScheduledTask -TaskName 'Groundcrew skill-scout' -Force -Settings $set `
     -Trigger (New-ScheduledTaskTrigger -Weekly -DaysOfWeek Monday -At 8:00am) `
     -Action (New-ScheduledTaskAction -Execute $py -Argument "-3 `"$env:USERPROFILE\.claude\skill-scout\skill_scout.py`"")
   Register-ScheduledTask -TaskName 'Groundcrew usage review' -Force -Settings $set `
     -Trigger (New-ScheduledTaskTrigger -Weekly -DaysOfWeek Monday -At 8:30am) `
     -Action (New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$env:USERPROFILE\.claude\usage-review\weekly.ps1`"")
   ```
8. **Start new chats in `Claude`.** In Windows Terminal, Settings → Defaults →
   Starting directory: `%USERPROFILE%\Claude`. Then add this to `$PROFILE`
   once, between the marker lines (skip it if the first marker is already
   there), so `claude` started from the home folder opens in `Claude`:
   ```powershell
   # >>> groundcrew claude workspace >>>
   function claude {
     $exe = Get-Command claude -CommandType Application, ExternalScript | Select-Object -First 1
     if ((Get-Location).Path -eq $HOME -and (Test-Path "$HOME\Claude")) {
       Push-Location "$HOME\Claude"; try { & $exe @args } finally { Pop-Location }
     } else { & $exe @args }
   }
   # <<< groundcrew claude workspace <<<
   ```
   The Claude desktop app has no setting for a default local folder. Show the
   user how to pick `%USERPROFILE%\Claude` with the project folder control, or
   save it as a Local environment in the environment selector.
9. **Check.** List what you copied, show `Get-ScheduledTask -TaskName 'Groundcrew*'`,
   and start one `claude` session from `Downloads` to see the workspace note
   appear (from the home folder, the function above already moves it to
   `Claude`).

**House rules while you work here:** this repo ships an agent-agnostic ruleset at
[`payload/AGENTS.md`](payload/AGENTS.md) — read it and follow it. In short: never
force-push or commit secrets, stay in scope, verify before claiming done, and ask
when a decision is genuinely the user's to make.

---

## Roadmap

- **Now** — macOS + Linux core toolchain, practices payload, agent-driven module
  picker (this).
- **Next** — more optional modules, the starter vault fleshed out, an interactive
  bash picker for people not using an agent.
- **Later** — a double-click Windows `.exe` that installs WSL2 and runs this, so a
  newcomer never touches a terminal.

## Design

The full design lives in [`docs/specs/`](docs/specs/).
