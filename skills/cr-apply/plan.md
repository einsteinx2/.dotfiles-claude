# /cr-apply: the backup and the slice plan

### Phase 0a: backup branch (once per report)

Before any fix, create a backup of the current branch at the current HEAD:

```
git branch <branch>-backup-<YYYYMMDD-HHMM>
```

Work continues on the current branch. The backup branch is the untouched copy. Write the backup
branch name and its SHA into the `## Fix plan` section (Phase 0b). If the report already names a
backup branch, create no second one.

Run each rebase of this run with `git -c rebase.updateRefs=false rebase`. With the setting
`rebase.updateRefs` of the user, git moves each other branch that points into the rebased
range, also the backup branch.

### Phase 0b: slice plan (once per report)

If the report already has a `## Fix plan` section with a `Files` column, skip this phase. Resume
at Phase 1: set each `running(...)` slice back to `open`, because its agent stopped before its
commits were integrated. If the `Backup branch:` line has no SHA, an earlier version of this
skill wrote it. Take the SHA from the creation entry of the backup branch, the last line of
`git reflog show --format=%H <backup-branch>`, and add it as `at <sha>`. If the branch has no
reflog, add `at unknown`. Each slot that a `failed` slice names stays retired. If a slice is
`integrated`, the baseline check of this run covers it: treat each failure of that check as a
failure of a batch check, and fix it.

If the report has a `## Fix plan` section without a `Files` column, an earlier version of this
skill wrote it. Rename its heading to `## Fix plan (earlier run)`. Then build a new plan from the
findings that have no `- **Status:**` line.

Otherwise, read the report once and build the plan:

1. Collect every finding. A finding starts with `### <ID>. <title>` and carries a
   `- **Location:**` line.
2. Read the "Cross-agent convergences" table (if present). Each row is one defect reported
   under several IDs. Treat each row as one work item that closes all of its IDs.
3. Group the findings by code area: app, directory, or component, for example the backend,
   the web frontend, and the native app. Never group by severity. The group names the area in
   the plan and in the summaries.
4. Give each finding a file set: the files of its `- **Location:**` lines, and each file that
   its fix can change. Such a file is a shared type, a shared helper, the callers of a changed
   function signature, a lockfile, a migration, a generated file, or a test file that covers the
   changed code. Use the text of the finding to find them. A path that ends with `/` stands for
   each file under that directory. If you cannot tell which files a fix changes, use the
   directory.
5. Split each group into slices. One agent applies one slice. Apply these rules:
   - Aim for 4 to 10 findings in a slice. Never put more than 15 findings in a slice.
   - Put two findings in one slice if their file sets have a common file, unless the slice then
     gets more than 15 findings.
   - A convergence row stays in one slice.
   - If many findings share one file, split them into slices of up to 15 findings. These slices
     have a common file, so they run one after the other (Phase 1).
   - If a group has small slices left, merge them into one slice of that group.
   - One slice for a group is always correct. It is only slower.
6. Give each slice its file set: the union of the file sets of its findings.
7. Order the slices by their highest severity, the most severe first (Critical, then High).
   Keep the slices of one group together within a severity.
8. Insert a `## Fix plan` section directly after the metadata header of the report:

```
## Fix plan

Backup branch: `<name>` at `<sha>`
Merge base: `<sha>` (with `<base branch>`)
Slots: none
Excluded: none

| # | Group | Findings | Files | Status |
|---|---|---|---|---|
| 1 | <area> | <ID, ID, ...> | `<path>`, `<dir>/` | open |
| 2 | <area> | <ID, ID, ...> | `<path>` | open |
```
