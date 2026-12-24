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

**After a compaction of the conversation, read this file (`${CLAUDE_SKILL_DIR}/SKILL.md`) again. From
then on, before each step that uses a side file, read that file again if its text is not in your
context.** This includes `integrate.md` for each integration, and `agent-prompt.md` for each agent that
you start and for each fix or fold that you make: its item 4 is the commit placement. Then continue at
the step that you were at. The agents and the checks in the background still run, so do not resume as
Phase 0b of `plan.md` says: that resets the slot of an agent at work.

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
- Refuse if `subjects=$(git log --format=%s <REWRITE_BASE>..HEAD) && grep -cE '^(fixup|amend|squash)!' <<<"$subjects"`
  does not print `0`. If it prints another number, each autosquash of this run would also move
  such a commit, maybe into the wrong commit. Tell the user to fold or reword it first.
  `integrate-slices.sh` makes the same check. If it prints an error, git failed: give it to the user.

### Phase 0: backup and slice plan

Read `${CLAUDE_SKILL_DIR}/plan.md` and follow it. It makes the backup branch, and it writes the
`## Fix plan` section with the slices into the report, or resumes an earlier plan.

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
   - Read `${CLAUDE_SKILL_DIR}/agent-prompt.md` if its text is not in your context (see "The agent
     prompt"). Call the Agent tool with `subagent_type: general-purpose` and `run_in_background: true`.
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

Read `${CLAUDE_SKILL_DIR}/integrate.md` if its text is not in your context, and follow it. It handles
the check output, runs `integrate-slices.sh`, folds what the script left, verifies the branch, and says
when a slice fails and its slot is **retired**.

Handle a failure as that file says. A failed slice does not stop the run, with one exception: if the
check of the branch fails (step 4 of that file), start no new slice, let the running agents finish, and
stop.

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
  the code of the failure. Use the commit placement of `agent-prompt.md` (item 4), with one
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
- the text of `${CLAUDE_SKILL_DIR}/agent-prompt.md`, verbatim, with `<WORKTREE>` replaced by the absolute
  path of the slot. This text is the "agent rule block" of the other sections.

### Phase 2 and the final summary

When no agent works and no slice can start, read `${CLAUDE_SKILL_DIR}/finish.md` and follow it. It
removes the slots, settles the open bugs, runs the final batch check, and gives the summary.

### Rules

- Run each rebase with `git -c rebase.updateRefs=false rebase`. Otherwise git can move the backup branch.
- Never push. Never open a pull request. The user validates and pushes.
- Never rewrite a commit that is in the base branch. Never rewrite a pushed commit of the
  branch unless the user or the instructions of the project say so.
- A fix that you make yourself (a check that fails, an open bug of Phase 2)
  follows the commit placement rule of the agents (`agent-prompt.md`, item 4): amend first, a new
  commit as the fallback.
- Never use bare `git stash`.
- Never run two agents in the same checkout at the same time. Each agent uses its own slot.
- Never run two slices with a common file at the same time.
- Only the orchestrator changes the branch, and only in the checkout of the session.
- The report file stays untracked. Do not commit it, stage it, or add it to `.gitignore`.
