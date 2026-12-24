# /cr-apply: after the last slice

### Phase 2: after the last slice

1. Remove each slot of the `Slots:` line that is not retired, and remove its `w<K>` from the
   line: `git worktree remove --force <slot path>` and
   `git branch -D cr-apply/<branch>/w<K>`. Give each removal as one command with a literal path.
2. If the `Slots:` line is now empty, remove each pattern of the `Excluded:` line from
   `<main clone>/.git/info/exclude`, and set the line to `Excluded: none`. Keep the patterns in
   these two cases:
   - A retired slot remains: the slot still holds the check output.
   - `git worktree list` shows a slot of another run, a path that contains
     `/.claude/worktrees/cr-apply-`. That run can rely on the patterns: without them, its
     integration fails on the check output, and its slot reset deletes the check output.
3. Settle each bug that is still open: each `skipped` finding (with `--group`, only of that group),
   and each failure that the baseline check left. Treat it as the section "Findings that you do not
   fix" of the rule `workflow.md` says. If that section asks for a fix, make it yourself, and
   commit and fold it as in "Batch check". Write the result into the `- **Status:**` line of the
   finding: `fixed(...)`, or `skipped(<reason>, <link of the issue, if any>)`.
4. Run a final batch check with the full set of commands, also if the last batch check passed.
   It covers each package, not only the packages of the last batch. Fix its failures as in
   "Batch check".
5. Verify the branch state:
   - `git status --porcelain` shows only untracked files.
   - `subjects=$(git log --format=%s <REWRITE_BASE>..HEAD) && grep -cE '^(fixup|amend|squash)!' <<<"$subjects"`
     prints `0`. If git fails, it prints an error and no number.
   - `git rev-list --count <MERGE_BASE>..HEAD` grew only by the normal commits that the agents
     and you kept, each with its reason.
   - Each finding ID of each `done` slice has a `- **Status:**` line in the report.

### Final summary

When the loop stops, report:

- the open bugs and the links of the issues of Phase 2, first,
- counts per status: fixed, skipped, n/a, failed, and the number of findings in slices that
  are still `open`,
- each `failed` slice with its reason, its slot path, and its branch, and each `open` slice
  that a failed slice blocked,
- the amended commits, and each new normal commit with its reason,
- the result of the final batch check, each fix that you made after a batch check, and each
  failure that the baseline check showed,
- `git rev-list --count <MERGE_BASE>..HEAD` at the start and at the end,
- each pattern that stays in `<main clone>/.git/info/exclude`, with the reason (see Phase 2),
- the backup branch name, and the command to restore it:
  `git reset --hard <backup-branch>`. First check that `git rev-parse <backup-branch>` still
  prints the SHA of the fix plan. If it does not, give `git reset --hard <that sha>` instead,
  and say that the backup branch moved. If the SHA is `unknown`, give no reset command, and say
  that the backup cannot be verified,
- one line `Agents: implementer on <model>, effort <effort>`. Write `default` for a value that
  you did not pass. Use only this line format for the model and the effort of the agents,
- a `## Decisions I made for you` section, last: every decision entry of every agent, in table
  order, with the marked smaller, safe options first. Leave out the `Rejected:` text of each
  entry. Do not ask the user about any of them.
