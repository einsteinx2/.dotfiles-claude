---
name: cr-apply
description: Validate and apply the findings from a /cr-deep or /cr-deep-codex report file. Splits the findings into slices by code area and by file, runs up to N isolated agents at the same time (one reused worktree each, slices with a common file never at the same time, no nested agents), integrates each slice as soon as its agent finishes, runs the build and the tests itself in batches while the agents continue, amends fixes into the branch commit that introduced the defect, and marks each finding fixed or skipped in the report. Pass the report path; defaults to the newest code-review-*.md at the repo root. Pass --parallel <n> for the number of agents (default 6), and --model / --effort to set the model and the effort of the fix agents (role implementer).
disable-model-invocation: true
argument-hint: "[report-path] [--group <name>] [--parallel <n>] [--model <alias>] [--effort <level>]"
---

Apply the findings from a `/cr-deep` or `/cr-deep-codex` report. You are the **orchestrator**. You
run in the main session. You plan the slices, start the agents, integrate their commits, and run
the build and the tests. You do not read source files or diffs yourself, except to fix a check
that failed and to settle the bugs that stay open (Phase 2). The agents do the work, and only
their final messages enter your context.

A deep review report holds 50 to 250 findings. One agent after another takes many hours. Thus
this skill keeps up to N agents at work at all times, and it starts a new agent as soon as one
finishes. The agents write code and run only light checks: the type check of one package, or
single test files. You run the full build and the full tests on a batch of integrated slices,
one batch at a time, while the agents continue. Thus the coding runs in parallel, and the full
builds and test runs do not compete for the CPU and the disk.

**After a compaction of the conversation, read `${CLAUDE_SKILL_DIR}/SKILL.md` again in full before
the next step.** Claude Code keeps at most the first 5,000 tokens of a skill, and the batch check,
the agent prompt, Phase 2, and the rules come after them. Then continue at the step that you were at.
The agents and the checks in the background still run, so do not resume as Phase 0b says: that
resets the slot of an agent at work.

Arguments: `$ARGUMENTS`

### Input

- The first argument that is not an option and not the value of an option is the report path.
  The values of `--group`, `--parallel`, `--model`, and `--effort` are not the report path. If
  there is no report path, use the newest `code-review-*.md` at the repo root.
- `--group <name>` runs only the slices of one named group and then stops.
- `--parallel <n>` sets N, the largest number of agents that work at the same time. The default
  is 6. Use a value from 1 to 10. `--parallel 1` runs one slice after the other.
- `--model <alias>` and `--effort <level>` set the model and the effort of the agents. Each
  agent has the role `implementer`. Before the first slice, find the model and the effort for
  this role once. Find each of the two separately. Use the first source that gives a value:
  1. `--model` or `--effort` in the arguments.
  2. An instruction of the user in this conversation.
  3. The row `implementer` of the role table of the user, if your instructions hold a role
     table.
  4. No value.

  Use these values for each Agent call of this run.
- Refuse to run on the default branch (`main` or `master`).
- Refuse if `git status --porcelain` shows staged or unstaged changes to tracked files.
  Untracked files are fine.
- Find the base branch: the base of the open pull request of the branch. With no pull
  request, it is the default branch of `origin`, then the local `main` or `master`. Use the
  copy on `origin` if there is one. If the base of the pull request is not fetched, stop and
  say so.
- Record `MERGE_BASE=$(git merge-base <base branch> HEAD)`. A commit in the base branch is
  never rewritten.
- Record `REWRITE_BASE`, the boundary of the history that this run can rewrite. Every amend
  and fixup target must be inside `$REWRITE_BASE..HEAD`, so that no pushed commit changes.
  Run `git rev-list --reverse <MERGE_BASE>..HEAD --not --remotes`: it lists the commits that
  no remote branch holds, the oldest first. If it lists a commit, `REWRITE_BASE` is the parent
  of the first one. If it lists none, `REWRITE_BASE` is HEAD, and each fix becomes a normal
  commit. If the user or the instructions of the
  project say that the run can rewrite the pushed commits of an open pull request, use `MERGE_BASE`.
- Refuse if `git rev-list --merges <MERGE_BASE>..HEAD` prints a line. The autosquash rebase
  that folds each fixup would flatten the merge commits of the branch. Tell the user to rebase
  the branch onto its base branch first.
- Refuse if `git log --format=%s <REWRITE_BASE>..HEAD | grep -cE '^(fixup|amend|squash)!'` does
  not print `0`. Each autosquash of this run would also move that commit, maybe into the wrong
  commit. Tell the user to fold or reword it first. `integrate-slices.sh` makes the same check.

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

Status values for a slice: `open`, `running(w<K>, <slice base sha>)`, `integrated`, `done`,
`failed(w<K>, <reason>)`. `w<K>` names the slot of the slice. `integrated` means that the
commits of the slice are on the branch, and that no batch check (see "Batch check") has covered
them yet. `done` means that a batch check passed with them.

The `Slots:` line lists the slots that the runs of this report created and did not remove, for
example `Slots: w1, w2`.

The `Excluded:` line lists the patterns that the runs of this report added to
`<main clone>/.git/info/exclude`, for example ``Excluded: `/node_modules/` ``. Each pattern
covers the output of a light check that the project does not ignore (see "Integrate a slice").
If a fix plan has no `Excluded:` line, add `Excluded: none` under the `Slots:` line.

### Phase 1: run the slices, up to N agents at a time

#### Worktree slots

Each agent works in its own git worktree, a **slot**. A slot stays in place for the whole run.
When its agent finishes, the next slice uses the same slot. Thus the run creates no more than N
worktrees, plus one for each failed slice, and only the first agent of a slot installs the
dependencies for its light checks.

- `<main clone>` is the parent directory of `git rev-parse --path-format=absolute --git-common-dir`.
- `<slug>` is the name of the current branch with each `/` replaced by `-`.
- Slot K has the path `<main clone>/.claude/worktrees/cr-apply-<slug>-w<K>` and the branch
  `cr-apply/<branch>/w<K>`, where `<branch>` is the name of the current branch as it is. K
  starts at 1. Two branches can have the same slug (`a/b` and `a-b`), but never the same slot
  branch. Thus a slot belongs to this run only if its worktree has the slot branch of this run.
- Before the first slot, run `git -C <main clone> check-ignore -q .claude/worktrees/x`. If it
  fails, add `.claude/worktrees/` to `.git/info/exclude` of the main clone.
- To create a slot, run `git worktree add -b cr-apply/<branch>/w<K> <slot path> HEAD`. Then
  add `w<K>` to the `Slots:` line of the fix plan.
- If a slot that the `Slots:` line names already exists from an earlier run, reuse it, unless
  a `failed` slice names it. Never reuse or reset a slot that the `Slots:` line does not name:
  it can hold the work of a failed slice of an earlier report.
- To give a slot to a new slice, run `git -C <slot path> reset --hard <HEAD of the branch>`,
  then `git -C <slot path> clean -fd`. The clean removes the untracked files that a stopped
  agent of an earlier run left. It keeps the ignored files, such as installed dependencies.
  The run never resets a retired slot (see "Integrate a slice"). A slot that a `failed` slice
  names is retired.
- Create a slot only when a slice needs it. A plan of 3 slices needs no more than 3 slots.
- A new slot takes the lowest free K. A K is free if no worktree and no branch use its path or
  its branch name, and no `failed` slice names it.

#### Start rule

A slice can start if all of these are true:

- Its status is `open`, and it is in the named group if `--group` is set.
- Fewer than N agents work.
- No `running` slice has a common file with it. A directory entry `<dir>/` has a common file
  with each path under it.
- No `failed` slice has a common file with it.
- No `open` slice above it in the table has a common file with it. This keeps the order of the
  slices that share a file.

#### The loop

1. Start each slice that can start, in table order. For each slice:
   - Take a free slot and reset it to the current HEAD of the branch. Record that SHA as the
     slice base.
   - Set the status of the slice to `running(w<K>, <slice base sha>)`.
   - Call the Agent tool with `subagent_type: general-purpose` and `run_in_background: true`.
     Pass the `model` and `effort` parameters only if a source in "Input" gave a value. Never
     use `subagent_type: "fork"`: a fork ignores the `model` and `effort` parameters.

   Send all Agent calls of one step in one message, so that the agents work at the same time.
2. After the first start only: run the baseline check (see "Batch check"). The agents work
   while it runs.
3. Wait for an agent to finish. The Agent tool notifies you when a background agent finishes.
   Do not poll. If you have no integration and no check to do, end your turn until the next
   notification. If your Agent tool has no background mode and waits for all agents of a
   message, handle them one at a time in the order they finished.
4. Integrate the slice of each agent that finished (see below).
5. If a batch check is due, run it (see "Batch check").
6. Go to step 1. Stop when no agent works and no slice can start.

The checkout of the session does one thing at a time: an integration, or a batch check with its
fixes. An agent that finishes during a batch check waits, with its slot, until the check is
complete. The one exception is a slice that the fix of a failed check must wait for (see "Batch
check"). The other agents continue in their slots.

#### Integrate a slice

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
2. Run `${CLAUDE_SKILL_DIR}/integrate-slices.sh <REWRITE_BASE> <slice base sha> cr-apply/<branch>/w<K>`.
   The script is `integrate-slices.sh` in the directory of this skill (`${CLAUDE_SKILL_DIR}`).
   It cherry-picks each commit of the slice in order and folds each `fixup!` commit at once.
   If a fold conflicts, it keeps the fix as a normal commit on top of the branch. If the branch
   already holds the change of a commit, it drops that commit. It prints one line for each
   commit of the slice.

   If the script succeeds, fold what it left on top. For each `on-top(fold conflict)` line,
   fold that commit into its target by hand: `git -c rebase.updateRefs=false rebase -i
   <REWRITE_BASE>` with a `fixup` line after the target, with each conflict resolved. Check each
   plain `on-top` commit against the commit placement rule of the agents; if a commit of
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
3. If the script exits 1, a cherry-pick failed. The commits before the failed commit stay
   integrated. Set the slice to `failed(w<K>, <reason>)`, retire the slot, and go to step 5.
   If it exits 2, it changed nothing: the branch holds a `fixup!`, `amend!`, or `squash!`
   commit after `<REWRITE_BASE>`. Fold that commit or turn it into a normal commit, then run the
   script again.
4. Verify the branch:
   - `git status --porcelain` shows only untracked files.
   - `git log --format=%s <REWRITE_BASE>..HEAD | grep -cE '^(fixup|amend|squash)!'` prints `0`.
     A pushed `fixup!` commit before `<REWRITE_BASE>` stays as it is.
   - Each finding ID of the slice has a `- **Status:**` line in the report. If a line is
     missing, add it from the final message of the agent.

   If the branch check fails, set the slice to `failed(w<K>, <reason>)`, retire the slot, start
   no new slice, and let the running agents finish. Then stop and report: the next integration
   needs a clean branch. Otherwise set the slice to `integrated`.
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

A failed slice does not stop the run. The other slices continue. Each open slice with a common
file stays `open`, and the final summary names it. In the report, change the status of each `fixed`
finding of the failed slice to `failed(not integrated, w<K>)`, unless `integrate-slices.sh` printed
a `folded`, `on-top`, or `dropped` line for each commit of the finding.

#### Batch check

The agents run no full build and no full test run. You run them in the checkout of the session,
on a batch of integrated slices. Only one batch check runs at a time.

- **Commands.** Use the build, the type check, the lint, and the tests that the project
  documents, for example in its `CLAUDE.md`, `package.json`, or `Makefile`. If the project can
  check single packages, check the packages that the batch changed, and the tests that the
  agents named. If the checkout has no installed dependencies, run the lockfile-only install
  command of the project first, for example `pnpm install --frozen-lockfile --prefer-offline`.
- **Long checks.** If a check can take more than a few minutes, run it with the Bash parameter
  `run_in_background`, and wait for its notification. Handle agent notifications as they come:
  start no integration until the check and its fixes are complete, except the integration
  that a fix must wait for (see below).
- **The baseline check** runs once in each run of this skill, before the first integration. Run the full
  set of commands. Record each failure. A later failure that the baseline shows too is not a
  failure of a slice. Fix it like the other failures if the fix is small. Otherwise settle it in
  Phase 2.
- **When a batch check is due.** A check is due if no check runs and two or more slices are
  `integrated`. A check is also due if one slice is `integrated` and no agent works.
- **If the check passes,** set each `integrated` slice that it covered to `done`.
- **If the check fails,** fix the failure yourself in the checkout of the session. Read only
  the code of the failure. Use the commit placement of the agent rule block (item 4), with one
  change: fold each fixup at once with `GIT_SEQUENCE_EDITOR=: git -c rebase.updateRefs=false
  rebase -i --autosquash <REWRITE_BASE>`. Run it only if the target is in
  `<REWRITE_BASE>..HEAD~1`: a fix of an older commit is a normal commit, also if a commit of the
  range has the same subject. Autosquash also matches a prefix of a subject. Thus run it only if
  exactly one commit of `<REWRITE_BASE>..HEAD~1` has the target subject. If two or more commits
  have it, fold the fixup by hand with a `fixup` line after the target. If the rebase stops on a
  conflict, run `git rebase --abort`, and turn the fixup into a normal commit with
  `git commit --amend -m "<message>"`. Then run the check again.
- Before your fix changes a file of a `running` slice, wait for the agent of that slice. Then
  integrate its slice (see "Integrate a slice"), and make your fix after that. Otherwise the
  cherry-pick of that slice conflicts with your fix, and the slice fails. The slice joins the
  batch: the next run of the check covers it. Start no slice until each fix of the check is
  committed: a slice that starts before the fix can share a file with it.
- If the check still fails after three fix attempts, start no new slice. Let the running agents
  finish, integrate their slices, and stop. Report the failure and the slices of the batch.
- Print one line for each batch check: the slices that it covered, the result, and each fix
  that you made.

#### The agent prompt

Each agent prompt must carry:

- the report path, as an absolute path,
- the group name, the slice number, and the finding IDs of the slice,
- the file set of the slice,
- the rewrite-base SHA (`REWRITE_BASE`),
- the absolute path of the slot,
- the block "Tool rules" of the rule `bash-tool.md` ("Subagents"), verbatim,
- the rule block below, verbatim, with `<WORKTREE>` replaced by the absolute path of the slot.

```
You apply a set of code-review findings. Do the whole set yourself in this one context.

CRITICAL: do NOT call the Agent tool. Do not spawn any sub-agent, parallel agent, background
agent, or finder. Do not use any multi-agent orchestration. One agent does this set: you.

1. Validate first. For each finding ID, read the finding in the report, then read the cited
   code in your worktree. Confirm the defect is real and still present. Decide one status:
   `fixed`, `skipped(<reason>)`, or `n/a(<note>)`. Apply no fix for a finding that does not
   hold. A convergence row is one fix that closes all of its IDs; give each ID the same status.
   A product, design, or naming choice is not a reason to skip. If the finding has a
   `- **Decision:**` line, apply that option. If the fix needs a choice that the report does not
   make, choose the option you recommend and apply it. If no option is clearly best, or the
   options differ in large scope, apply the smaller, safe option.
2. Apply the fixes for the whole set. Fix sibling defects of the same shape inside the files of
   the set. Add or change a test for a changed behavior, inside your file set.
   Checks: other agents work on the same machine at the same time, and the orchestrator runs
   the full build and the full tests after it integrates your commits. Thus run only light
   checks that cover your changes:
   - Permitted: the type check or the compile of the one package that you changed, a lint of
     the files that you changed, and the single test files or test names that cover them.
   - Not permitted: a full build, a build of an app bundle, a run of the full test suite, an
     end-to-end or UI test, a Simulator, a dev server.
   - Use the commands that the project documents, for example in its `CLAUDE.md`,
     `package.json`, or `Makefile`. If a light check needs installed dependencies, run the
     lockfile-only install command of the project in the worktree first, for example
     `pnpm install --frozen-lockfile --prefer-offline` or `npm ci`. An earlier agent of this
     worktree can have installed them already.
   - If no light check exists for a change, read the types, the imports, and each caller of a
     changed signature with care.
   Report the result of every check that you ran.
3. Worktree. Other agents apply other findings of this report at the same time, each in its own
   git worktree. Your worktree is `<WORKTREE>`. Do every read of code, every edit, every check,
   and every git command in `<WORKTREE>`: use absolute paths and `git -C`, not `cd`. Read each
   file of the worktree with the Read tool before you edit it. The report file is
   the one exception: edit it at the absolute path you were given. Never edit a source file in
   the main checkout. Change only the files of your file set: a different agent can own each
   other file. If a fix needs a file outside your file set, do not apply it; mark the finding
   `skipped(needs <file>, outside the slice)`.
4. Commit placement. Amend first: a fix of code that this branch adds goes into the commit that
   it belongs to. A new commit is the fallback.
   - Find the target in `<REWRITE_BASE>..HEAD`. A commit older than that range is in the base
     branch or pushed: never target it. For a defect, it is the commit that introduced
     the lines (`git blame`, `git log -L`). For a new test, a guard, or a doc fix of code of the
     range, it is the commit of the feature that the fix completes.
   - With a target, stage only that fix and run
     `git commit --fixup=<sha> -m "<message>" -m "Fixup-Target: <full sha>"`. Get the full
     SHA with `git rev-parse <sha>`. The fixup subject names only the subject of the target, and
     two commits can have the same subject: the trailer names the exact target. Write one
     `Fixup-Target` line, as the last paragraph.
     Write `<message>` as a complete, normal commit message for the fix. The orchestrator uses
     it if the fixup does not fold. If the fix spans several commits, split it into one fixup
     per commit when each part makes sense alone; else target the commit of its main part.
   - Make a normal commit only if the fix corrects code that is older than the range, or if it
     fits no commit of the range. Never force a fix into a commit where it does not fit, and
     never stop because a fix cannot be amended: fall back to a normal commit and go on.
   - One fixup or one commit per independent fix. Never stage an unrelated change into a fixup.
   - Commit each change. Leave no uncommitted change and no untracked source file in the
     worktree. If a light check writes files that git does not ignore, for example a
     dependency folder or build output, keep them and do not commit them. List them in the
     final message as check output. The next agent of this worktree uses them again.
   - Do NOT run `git rebase`. Leave each `fixup!` commit in place. The orchestrator folds the
     fixups after you finish. Never use `git stash` (the stash stack is shared). Do not
     remove the worktree and do not change its branch.
5. Record status in the report. Under each finding's `- **Severity:**` line add one line:
   `- **Status:** fixed(<one line: where and how>)`, `- **Status:** skipped(<reason>)`, or
   `- **Status:** n/a(<note>)`. If the finding already has a `- **Status:**` line from a run
   that stopped, replace it. Change only the findings of your set. Change nothing else in the
   report, also not the `## Fix plan` section. Do not commit the report file. Other agents and
   the orchestrator edit the report at the same time: if an edit fails because the file
   changed, read the file again and repeat the edit.
6. Never push. Never open a pull request.
7. Final message. This is the only thing the orchestrator sees. Include, in this order:
   - one line per finding ID: the status and a short detail, and for `fixed` the first line of
     `<message>` of each commit of the fix,
   - the subjects of the commits you amended or targeted with a fixup, and the subject of each
     new normal commit with its reason: older code, or no commit of the range fits,
   - each file that you changed outside the file set of the slice (there should be none),
   - the light checks that you ran and their results, verbatim where short,
   - check output: each path that a light check wrote and that git does not ignore (write
     `none` if there is none). Run `git -C <WORKTREE> status --porcelain --untracked-files=normal`
     after your last commit, and copy the path of each `??` line of check output exactly as git
     prints it. Git
     shows a new directory as one line, for example `.cache/`: list that line, not a path
     inside it,
   - the checks that cover your changes, for the orchestrator to run: the packages, and the
     test files or test names,
   - the decisions you made, one numbered entry each: the finding ID, the choice in bold, one
     sentence on why, and `Rejected:` with each option not taken and its reason in a few words.
     The orchestrator prints the choice and the sentence on why. Mark a smaller, safe
     option of a large-scope choice. Do not ask the user; the orchestrator lists them,
   - notes: a finding you were unsure about, an adjacent defect outside the set (with the file,
     the function, and the evidence), a change that you could not check.
```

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
   - `git log --format=%s <REWRITE_BASE>..HEAD | grep -cE '^(fixup|amend|squash)!'` prints `0`.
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

### Rules

- Never push. Never open a pull request. The user validates and pushes.
- Never rewrite a commit that is in the base branch. Never rewrite a pushed commit of the
  branch unless the user or the instructions of the project say so.
- A fix that you make yourself (a check that fails, an open bug of Phase 2)
  follows the commit placement rule of the agents: amend first, a new commit as the fallback.
- Never use bare `git stash`.
- Never run two agents in the same checkout at the same time. Each agent uses its own slot.
- Never run two slices with a common file at the same time.
- Only the orchestrator changes the branch, and only in the checkout of the session.
- The report file stays untracked. Do not commit it, stage it, or add it to `.gitignore`.
