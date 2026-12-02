# The Claude workspace

This folder is a container of independent projects, not one project. Each
subfolder is its own project with its own files, history and rules.

- **Normal work happens in a project's own folder.** Open `~/Claude/<project>`
  (or `cd` into it) rather than working from here.
- **New projects go in `~/Claude/<project-name>`**: a short, lowercase,
  hyphenated name. Create the folder, then work inside it with absolute paths.
- **Leave sibling projects alone.** Do not read, edit or move another project
  unless the user asks you to include it.
- **One agent per folder at a time.** Two agents editing the same project at
  once overwrite each other's work, unless isolated git worktrees are in use.
- `usage-review/` holds the weekly usage report (written every Monday); it is
  not a project.
