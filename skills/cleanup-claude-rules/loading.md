# How Claude Code loads the instruction files

These facts drive each decision of the cleanup. They agree with the Claude Code documentation
of December 2026 (`https://code.claude.com/docs/en/memory`). If a fact here decides a large
change and you doubt it, read that page first.

- **Loaded at launch:**
  - `~/.claude/CLAUDE.md`.
  - The `CLAUDE.md` and `CLAUDE.local.md` files of the working directory and of each directory
    above it.
  - Each file below `.claude/rules/` of those directories that has no `paths` frontmatter. The
    personal rules in `~/.claude/rules/` load first, then the rules of the project.
- **Loaded on demand:**
  - The `CLAUDE.md`, the `CLAUDE.local.md`, and the `.claude/rules/` files of a subdirectory. They
    load when Claude reads, writes, or edits a file in that subdirectory.
  - A rules file with `paths` frontmatter. It loads when Claude reads, writes, or edits a file
    that matches a pattern. A change with a shell command such as `sed -i` does not load it.
- **The cut:** Claude Code loads only the start of a file that loads on demand and is over a limit.
  It adds a note that tells Claude to read the rest. The limit is per file, in characters: 40,000
  in a session with a context window of 200K, and 150,000 with 1M (200,000 on Opus 4.6 and
  Sonnet 4.6). Use 40,000, because a session or an agent with 200K can load the file too.
- A file that loads at launch is not cut, but Claude Code skips a `CLAUDE.md` of more than 4 MiB.
  With a context window of 200K, `/status` shows a warning above 40,000 characters.
- `AGENTS.md` loads by default only if the working directory and the directories above it have no
  `CLAUDE.md`, `.claude/CLAUDE.md`, or `CLAUDE.local.md`, or if a `CLAUDE.md` imports it. The
  `AGENTS.md` of a subdirectory loads only if that subdirectory has none of them either. The
  setting "Project instructions" of `/config` changes this.
- `paths` is the only frontmatter field that Claude Code reads from a rules file. It ignores
  each other field without an error. So a rule that has `globs` and no `paths` loads at launch, and
  so does a rule whose frontmatter does not parse.
- A project rules file behind a symlink to a target outside the working directory loads only after
  the user approves external imports, and never if it has `paths`. Do not add `paths` to it.
- An `@path` import loads together with the file that imports it. An import makes a long file
  easier to read, but it does not decrease the text that loads. The cut applies to it too, as its
  own file.
- The documentation gives a target of under 200 lines for each `CLAUDE.md` file.
