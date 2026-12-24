# /cr-apply: integrate a slice

Run each command from the repo root of the session (the checkout of the branch). Other agents
work in their own slots at the same time, and the integration does not touch the slots.

1. Run `git -C <slot path> status --porcelain --untracked-files=normal`. The option overrides a
   `status.showUntrackedFiles` setting of the user, so that git shows a new directory as one
   line, as the agent saw it. Git does not show ignored files, such as installed dependencies.
   Handle each line:
   - A `??` line is check output if its path is a check-output path of the agent, or lies
     under one. Check output comes from a light check that the project does not ignore. Check
     the check-output path first. Add no pattern if it holds a character that git shows in
     quotes (a space, a `"`, a control character, or a non-ASCII character), or a character
     with a special meaning in a gitignore pattern: `*`, `?`, `[`, `\`, or a leading `!` or
     `#`. Treat the `??` line as a file that the agent did not commit.
   - Otherwise run `git -C <slot path> ls-files -- <check-output path>`. If it prints nothing,
     add the check-output path as a pattern from the root, for example `/node_modules/`, to
     `<main clone>/.git/info/exclude`, and add the pattern to the `Excluded:` line of the fix
     plan. Each worktree reads this one exclude file, so the pattern covers each slot and the
     next agents.
   - If that `ls-files` command prints a line, the check-output path holds tracked files. Add no
     pattern: it can hide a source file in each worktree. Treat the `??` line as a file that the
     agent did not commit. Git shows a directory as one `??` line only if it holds no tracked
     file, so run the command on the check-output path, not on the path of the `??` line.
   - Each other line is a change or a new file that the agent did not commit. Set the slice to
     `failed(w<K>, uncommitted changes)`, retire the slot, and go to step 5.

   If you added a pattern, run the status command again and handle its lines the same way.
2. Run `<skill folder>/integrate-slices.sh <REWRITE_BASE> <slice base sha> cr-apply/<branch>/w<K>`.
   The skill folder is the folder of this file.
   It cherry-picks each commit of the slice in order and folds each `fixup!` commit at once.
   If a fold conflicts, it keeps the fix as a normal commit on top of the branch. If the branch
   already holds the change of a commit, it drops that commit. It prints one line for each
   commit of the slice.

   If the script succeeds, fold what it left on top. For each `on-top(fold conflict)` line,
   fold that commit into its target by hand: `git -c rebase.updateRefs=false rebase -i
   <REWRITE_BASE>` with a `fixup` line after the target, with each conflict resolved. Check each
   plain `on-top` commit against the commit placement rule of the agents (`agent-prompt.md`, item 4); if a commit of
   `<REWRITE_BASE>..HEAD` fits it, fold it the same way. The script folds a fixup only if
   exactly one commit of `<REWRITE_BASE>..HEAD` has its target subject. An
   `on-top(ambiguous fold target)`, `on-top(unclear fold target)`, `on-top(dropped target)`, or
   `on-top(fold conflict)` commit keeps its `Fixup-Target` trailer. Fold it by hand the same way
   into the commit that the trailer names. An earlier fold can rewrite that commit: then use
   the commit of `<REWRITE_BASE>..HEAD` with the same subject and author date. For a dropped
   target, use the commit that holds its change. Without a clear target, use `git blame` of the
   changed lines. Remove the trailer from each commit that stays on top. An
   `on-top(pushed target)` commit names a target at or before `<REWRITE_BASE>`: it stays on top.
   An `on-top(no fold target)` commit whose target is older than `<REWRITE_BASE>` stays on top.
   Keep a commit on top only for the reasons of that rule, or if the resolution would change the
   meaning of a later commit.
3. If the script exits 1, a cherry-pick or a git command failed. The commits before the failed
   commit stay integrated. After `FAILED HEAD lookup`, `FAILED rebase`, or `FAILED message
   change`, the branch also holds the failed commit: if it is still a `fixup!` commit, fold it or turn it into a normal
   commit. Set the slice to `failed(w<K>, <reason>)`, retire the slot, and go to step 5. If it
   exits 2, it changed nothing, and its message gives the reason:
   - The branch holds a `fixup!`, `amend!`, or `squash!` commit after `<REWRITE_BASE>`: fold that
     commit or turn it into a normal commit, then run the script again.
   - `not a commit` or `not a branch`: correct the argument, then run the script again. If the
     slice branch does not exist, set the slice to `failed(w<K>, no slice branch)`, retire the slot,
     and go to step 5.
   - `cannot read the commits after`: git failed, and its error is in the output. Integrate no
     slice before `git log <REWRITE_BASE>..HEAD` works again. If you cannot repair it, handle it
     as a failed branch check (step 4).
4. Verify the branch:
   - `git status --porcelain` shows only untracked files.
   - `subjects=$(git log --format=%s <REWRITE_BASE>..HEAD) && grep -cE '^(fixup|amend|squash)!' <<<"$subjects"`
     prints `0`. If git fails, it prints an error and no number.
     A pushed `fixup!` commit before `<REWRITE_BASE>` stays as it is.
   - Each finding ID of the slice has a `- **Status:**` line in the report. If a line is
     missing, add it from the final message of the agent.

   If the branch check fails, set the slice to `failed(w<K>, <reason>)`, retire the slot, start
   no new slice, and let the running agents finish. Do not integrate their slices: set each one to
   `failed(w<K>, not integrated)`, retire its slot, and change the status of its `fixed` findings to
   `failed(not integrated, w<K>)`, so that a resumed run does not reset the slot. Then stop and
   report: the next integration needs a clean branch. Otherwise set the slice to `integrated`.
5. Print a short summary of the slice for the user, not the final message of the agent: the
   counts per status, one line for each fix that matters (a bug, a safety or money point, a
   behavior change), and each problem that `integrate-slices.sh` reports. Put anything
   particularly important on its own line: a safety invariant, a behavior change, a finding
   left open, a defect outside the slice. Add each such defect to the report as a finding with
   the status `skipped(outside the slice, group <group of the slice>)`, so that a resumed run still
   has it for Phase 2. Keep the decisions of the agent for the final summary. If the user asks for
   the full messages, print them verbatim.

To **retire** a slot, keep its worktree and its branch as they are, and give it no other slice.
The user can inspect the work in it. To keep N slots in use, create a new slot with the lowest
free K when a slice needs one.

A failed slice does not stop the run, except if the branch check of step 4 fails. The other slices
continue. Each open slice with a common file stays `open`, and the final summary names it. In the report, change the status of each `fixed`
finding of the failed slice to `failed(not integrated, w<K>)`, unless `integrate-slices.sh` printed
a `folded`, `on-top`, or `dropped` line for each commit of the finding.
