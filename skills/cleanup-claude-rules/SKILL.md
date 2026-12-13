---
name: cleanup-claude-rules
description: Review and clean up all CLAUDE.md and .claude/rules files of the current repo against Claude Code best practices — fix the rule frontmatter key, de-duplicate, condense, and move path-specific detail into path-scoped rules to shrink baseline context. Use when CLAUDE.md/rules files have grown or drifted and need a maintenance pass.
disable-model-invocation: true
allowed-tools: Read, Grep, Glob, Edit, Write, Bash(ls:*), Bash(wc:*), Bash(git status:*), Bash(git diff:*), Bash(git ls-files:*)
---

# Clean up the Claude rules

Review every `CLAUDE.md` and `.claude/rules/*.md` file in this repo, apply the best-practice rubric below, **make the edits directly**, then summarize what changed. This is a maintenance pass on AI-instruction files only — do not change application code.

## Current instruction files

!`git ls-files '*CLAUDE.md' '.claude/rules/*.md' 2>/dev/null`

## How Claude Code loads these files (the mechanic that drives every decision)

- The **root `CLAUDE.md`** and any `.claude/rules/*.md` **without** a `paths:` frontmatter list load into context **every session** (baseline cost). Keep these small and high-signal.
- **Subdirectory `CLAUDE.md`** files and rules **with** a `paths:` list load **lazily** — only when Claude reads a file matching the path/glob. This is where path-specific detail belongs.
- The native frontmatter key is **`paths:`** (a YAML list of globs). **`globs:` is a Cursor convention that Claude Code silently ignores** — a rule keyed `globs:` has no recognized scope and therefore loads every session. Always verify rules use `paths:`, not `globs:`.
- `@import` does NOT save context (imported files load at launch). To reduce baseline, move content into `paths:`-scoped rules or skills — not imports.

Goal: **minimize always-loaded baseline context** while preserving every load-bearing fact, and keep each file scannable.

## Rubric

1. **Fix the frontmatter key.** Any rule using `globs:` → rename to `paths:`. Quote each pattern (YAML treats a leading `*` as an alias). Confirm the globs still match the intended files.
2. **Size.** Target **under 200 lines per `CLAUDE.md`**. Measure the bytes of the root `CLAUDE.md` too, because long lines hide the size. If the project gives its own size limit for an instruction file, apply that limit. Use markdown headers + bullets (not dense paragraphs). Be specific and verifiable ("API handlers live in `internal/api/`", not "keep files organized").
3. **One canonical home per fact.** If the same fact appears in multiple files, keep it in the single most-scoped file and replace the others with a one-line pointer (e.g. "See `.claude/rules/<file>.md`"). Watch for cross-file duplication of subsystem descriptions, safety rules, and setup steps.
4. **Push path-specific & procedural detail out of baseline.** Deep subsystem detail that only matters when editing specific files belongs in a `paths:`-scoped rule (or, if it's a multi-step procedure, a skill). Keep the **root `CLAUDE.md`** to cross-cutting facts every session needs: project overview, repo structure, conventions, safety invariants, and pointers to the rules.
5. **Preserve substance.** Relocate or condense — **never silently drop** load-bearing detail. When you move content, leave a one-line pointer where it used to live. If you tighten prose, keep every concrete value, file path, env var, and edge-case note. Do not invent or alter facts (double-check any number/port/path you retype).
6. **Respect project conventions.** If an instruction file of the project gives rules for the instruction files themselves, read it first and obey it. Match the existing file shape (frontmatter + `# Title` + bullets).

## Procedure

1. **Discover** every `CLAUDE.md` (root + nested) and `.claude/rules/*.md` (the injected list above is a starting point; confirm with Glob, and include the subfolders of `.claude/rules/`). Run `wc -l` on the files for the line counts, and `wc -c` on the root `CLAUDE.md` for its bytes. Read each one.
2. **Diagnose** against the rubric: note mis-keyed frontmatter, files over ~200 lines, duplicated facts, and always-loaded content that should be path-scoped.
3. **Apply edits directly** — rename keys, create/extend `paths:`-scoped rules for extracted detail, replace duplicates with pointers, and condense verbose sections. Create new rule files under `.claude/rules/` with a descriptive name and a `paths:` list scoped to the relevant code.
4. **Verify**: YAML frontmatter parses (quoted patterns); no `CLAUDE.md` exceeds 200 lines; no edit breaks a convention of the project; every relocated fact has exactly one canonical home plus a pointer where it was. Suggest the user run `/memory` to confirm the now-scoped rules are no longer in baseline.
5. **Summarize** in a short table: files changed, approximate baseline lines saved, duplication removed, and content relocated (and to where). Note anything you intentionally left unchanged and why.

If the files are already clean, say so and make no edits rather than churn them.
