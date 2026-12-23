# /cleanup-memory: the promotions

For each Promote, choose the target first:

| Target | Use it for |
| ------ | ---------- |
| Global `~/.claude/CLAUDE.md` | A personal preference that applies to all projects. It names no file, tool, or convention of one project. |
| Global rules file in `~/.claude/rules/` | The same kind of preference, if a rules file on that topic exists. |
| Project `CLAUDE.md` | A rule or fact about this repository that each teammate needs. Choose the file of a subdirectory if the rule applies only there. |
| Project rules file `.claude/rules/<topic>.md` | A rule for some files only. Give the files in the `paths:` frontmatter. |
| `CLAUDE.local.md` in the project root | A rule that is personal and applies only to this project. |
| Hook | A rule that must hold without exception, and that a program can check. |

If `CLAUDE_CONFIG_DIR` is set, the global files are in that directory and not in `~/.claude`.

If the project has an `AGENTS.md` and no `CLAUDE.md`, do not create a `CLAUDE.md` or a
`CLAUDE.local.md`: by default, Claude Code then stops reading the `AGENTS.md`. Use a file in
`.claude/rules/` instead. For a personal rule, name it `<topic>.local.md`.

Then do these steps:

1. Read the target file and the other instruction files that apply. If one of them already
   states the rule and counts (see "Rule or fact" in step 3 of `SKILL.md`), the memory is a Delete with hard
   evidence. Apply the Delete with the rules of the tier in step 5 of `SKILL.md` that fits it. Stop the steps for
   this memory.
2. If the target file or a directory above it is a symlink, resolve it. The real path is the
   target, and it can be in another repository. Name that repository in the proposal. If other
   people use that repository, a personal preference does not go there. Choose a file outside it that
   loads in the same projects, for example `~/.claude/rules/<topic>.local.md` for a preference for
   all projects, and resolve its path too. If the target does not count (see "Rule or fact" in
   step 3 of `SKILL.md`), choose another one or keep the memory.
3. Shorten the memory to the rule and its reason. Each line has a cost in each session that loads
   it. Write the text in the style of the target file, and choose the section that fits. Then run
   `wc -m` on the target, and add the text of all its promotions. Claude Code cuts a file that loads
   on demand after 40,000 characters in a session with a context window of 200K, so the sum stays
   below that and below each size limit of the project. If the target has no room, choose another
   file that loads in the same sessions.
4. Show the exact text, the file, and the position. Ask the user to approve it. Group the
   promotions in one `AskUserQuestion` call where possible.
5. If the user approves, make the edit and delete the memory in this run.
   - If git does not track the target file, or if the file has an uncommitted change, copy it into
     `targets/` in the backup directory before the first edit. Keep the directory names of the file
     in the copy, so that two files of the same name stay apart.
   - If the target file is in a repository, leave the edit as an uncommitted change.
   - If the target is a new `CLAUDE.local.md` or `<topic>.local.md` file in a repository, confirm
     with `git check-ignore` that git ignores it. If git does not ignore it, tell the user.
6. If the user rejects the promotion, keep the memory and add the line
   `Reviewed <YYYY-MM-DD>: kept by the user`.

For a hook target, do steps 1, 4, and 6 only: show what the hook checks and when it runs. Keep
the memory in this run. A later run deletes the memory when the hook exists.
