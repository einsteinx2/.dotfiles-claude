---
name: cr-apply
description: Validate and apply the findings from a /cr-deep or /cr-deep-codex report file. Groups findings by code area, runs the groups in sequence with 1 to 5 isolated agents per group (parallel agents only for findings in disjoint files, no nested agents), amends fixes into the branch commit that introduced the defect, and marks each finding fixed or skipped in the report. Pass the report path; defaults to the newest code-review-*.md at the repo root. Pass --model / --effort to set the model and the effort of the fix agents (role implementer).
disable-model-invocation: true
argument-hint: "[report-path] [--group <name>] [--model <alias>] [--effort <level>]"
---

Apply the findings from a `/cr-deep` or `/cr-deep-codex` report. You are the **orchestrator**. You
run in the main session. You plan the groups and dispatch 1 to 5 agents per group. You do not read
source files or diffs yourself. The agents do the work, and only their final messages enter your context.

Arguments: `$ARGUMENTS`

### Input

- The first argument that is not an option and not the value of an option is the report path.
  The values of `--group`, `--model`, and `--effort` are not the report path. If there is no
  report path, use the newest `code-review-*.md` at the repo root.
- `--group <name>` runs one named group and then stops.
- `--model <alias>` and `--effort <level>` set the model and the effort of the agents. Each
  agent has the role `implementer`. Before the first group, find the model and the effort for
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
- Find the base branch: the base of the open pull request of the branch. With no pull request,
  it is the default branch of `origin`, then the local `main` or `master`. Use the copy on
  `origin` if there is one. If the base of the pull request is not fetched, stop and say so.
- Record `MERGE_BASE=$(git merge-base <base branch> HEAD)`. Every amend target must be inside
  `$MERGE_BASE..HEAD`. A commit in the base branch is never rewritten.

### Phase 0a: backup branch (once per report)

Before any fix, create a backup of the current branch at the current HEAD:

```
git branch <branch>-backup-<YYYYMMDD-HHMM>
```

Work continues on the current branch. The backup branch is the untouched copy. Write the backup
branch name into the `## Fix plan` section (Phase 0b). If the report already names a backup
branch, create no second one.

### Phase 0b: group plan (once per report)

If the report already has a `## Fix plan` section, skip this phase and resume at the first
group whose status is `open`.

Otherwise, read the report once and build the plan:

1. Collect every finding. A finding starts with `### <ID>. <title>` and carries a
   `- **Location:**` line.
2. Read the "Cross-agent convergences" table (if present). Each row is one defect reported
   under several IDs. Treat each row as one work item that closes all of its IDs.
3. Group the findings by code area: app, directory, or component. Never group by severity.
   The goal is that several fixes land in the same files together, so one agent amends them
   in one pass. Aim for groups of 5 to 25 findings.
4. Order the groups by their highest severity, the most severe first (Critical, then High).
5. Split each group into slices. One agent applies one slice, and the agents of a group run at
   the same time. Use the `- **Location:**` lines to apply these rules:
   - Use 1 to 5 slices for a group.
   - No file appears in two slices. Put two findings that cite the same file in one slice.
   - A convergence row stays in one slice.
   - Put two findings in one slice if the fix for one of them can change a file of the other:
     a shared type, a shared helper, a changed function signature and its callers, a lockfile,
     a migration, or a generated file.
   - Each slice has 3 findings or more. Thus a group of fewer than 6 findings has one slice.
   - Balance the slices by the number of findings.
   - If you cannot tell that two findings are independent, put them in one slice. If the group
     does not split cleanly, use one slice. One slice is always correct; it is only slower.
6. Insert a `## Fix plan` section directly after the metadata header of the report:

```
## Fix plan

Backup branch: `<name>`
Merge base: `<sha>` (with `<base branch>`)

| # | Group | Findings | Slices | Status |
|---|---|---|---|---|
| 1 | <area> | <ID, ID, ...> | [<ID, ID, ...>] [<ID, ...>] | open |
| 2 | <area> | <ID, ID, ...> | 1 | open |
```

The `Slices` column holds `1` for a group with one slice. Otherwise it holds one bracketed list
of finding IDs for each slice.

Status values for a group: `open`, `done`, `failed(<reason>)`.

If a `## Fix plan` section from an earlier run has no `Slices` column, treat each group as one
slice.

### Phase 1: groups in sequence, 1 to 5 agents per group

Run the `open` groups in table order. Finish one group, with Phase 2, before you start the next
group. Never run two groups at the same time.

The `Slices` column of the group sets the mode:

- One slice: run the group in **single mode**.
- Two or more slices: run the group in **slice mode**.

Pass `model` and `effort` on an Agent call only if a source in "Input" gave a value. Never use
`subagent_type: "fork"`: a fork ignores the `model` and `effort` parameters.

Each agent prompt must carry:

- the report path, as an absolute path,
- the group number, the group name, and the finding IDs of the agent,
- the merge-base SHA,
- the block "Tool rules" of the rule `bash-tool.md` ("Subagents"), verbatim,
- the rule block below, verbatim, with the commit rules of the mode in place of
  `<COMMIT RULES>`.

#### Single mode

Call the Agent tool **once** with `subagent_type: general-purpose`. Pass the `model` and `effort`
parameters of the role `implementer` (see "Input"). The agent works in the main checkout and
rebases the branch itself. Wait for it to finish.

#### Slice mode

Agents in one checkout collide: each rebase rewrites the branch, and the checkout has one index.
Thus each slice agent works in its own git worktree, and no slice agent rebases.

1. Record `GROUP_BASE=$(git rev-parse HEAD)`.
2. Create one worktree for each slice, from the repo root:
   `git worktree add -b cr-apply/g<N>-s<K> .claude/worktrees/cr-apply-g<N>-s<K> HEAD`
3. Call the Agent tool once for each slice, with `subagent_type: general-purpose`. Pass the
   `model` and `effort` parameters of the role `implementer` (see "Input"). Send all
   calls of the group in one message, so the agents run at the same time. Add the absolute path
   of the worktree of the slice to each prompt.
4. Wait until all agents of the group finish. Do not integrate a slice before that.
5. Integrate the slices into the branch. Run from the repo root:
   `${CLAUDE_SKILL_DIR}/integrate-slices.sh <MERGE_BASE> <GROUP_BASE> cr-apply/g<N>-s1 cr-apply/g<N>-s2 ...`
   The script is `integrate-slices.sh` in the directory of this skill (`${CLAUDE_SKILL_DIR}`).
   It cherry-picks each slice commit in order and folds each `fixup!` commit at once. If a fold
   conflicts, it keeps the fix as a normal commit on top of the branch. It prints one line for
   each slice commit.
6. If the script exits with a non-zero status, a cherry-pick failed. Keep the worktrees and the
   slice branches. Set the group's row to `failed(<reason>)`, stop, and report the script output.
7. Fold what the script left on top. For each `on-top(fold conflict)` line, fold that commit
   into its target by hand: an interactive rebase with a `fixup` line after the target, with
   each conflict resolved. Check each plain `on-top` commit against the commit placement rule;
   if a commit of the range fits it, fold it the same way. Keep a commit on top only for the
   reasons of that rule, or if the resolution would change the meaning of a later commit.
8. Remove each worktree and each slice branch:
   `git worktree remove --force <path>` and `git branch -D cr-apply/g<N>-s<K>`.

#### Rule block for the agent prompt

```
You apply a set of code-review findings. Do the whole set yourself in this one context.

CRITICAL: do NOT call the Agent tool. Do not spawn any sub-agent, parallel agent, background
agent, or finder. Do not use any multi-agent orchestration. One agent does this set: you.

1. Validate first. For each finding ID, read the finding in the report, then read the cited
   code at the current HEAD. Confirm the defect is real and still present. Decide one status:
   `fixed`, `skipped(<reason>)`, or `n/a(<note>)`. Apply no fix for a finding that does not
   hold. A convergence row is one fix that closes all of its IDs; give each ID the same status.
   A product, design, or naming choice is not a reason to skip. If the finding has a
   `- **Decision:**` line, apply that option. If the fix needs a choice that the report does not
   make, choose the option you recommend and apply it. If no option is clearly best, or the
   options differ in large scope, apply the smaller, safe option.
2. Apply the fixes for the whole set. Fix sibling defects of the same shape inside the files of
   the set. Run the narrowest check that covers each change: the compile or type check of the
   package, or the affected test file. Use the commands that the project documents, for example
   in its `CLAUDE.md`, `package.json`, or `Makefile`. Report the result of every check.
<COMMIT RULES>
5. Record status in the report. Under each finding's `- **Severity:**` line add one line:
   `- **Status:** fixed(<one line: where and how>)`, `- **Status:** skipped(<reason>)`, or
   `- **Status:** n/a(<note>)`. Change only the findings of your set. Change nothing else in
   the report. Do not commit the report file. Other agents can edit the report at the same
   time: if an edit fails because the file changed, read the file again and repeat the edit.
6. Never push. Never open a pull request.
7. Final message. This is the only thing the orchestrator sees. Include, in this order:
   - one line per finding ID: the status and a short detail,
   - the subjects of the commits you amended or targeted with a fixup, and the subject of each
     new normal commit with its reason: older code, or no commit of the range fits,
   - the checks you ran and their results, verbatim where short,
   - the decisions you made, one numbered entry each: the finding ID, the choice in bold, one
     sentence on why, and `Rejected:` with each option not taken and its reason in a few words.
     The orchestrator prints the choice and the sentence on why. Mark a smaller, safe
     option of a large-scope choice. Do not ask the user; the orchestrator lists them,
   - notes: a finding you were unsure about, an adjacent defect outside the set, a check you
     could not run.
```

Commit rules for single mode:

```
3. Commit placement. Amend first: a fix of code that this branch adds goes into the commit that
   it belongs to. A new commit is the fallback.
   - Find the target in `<MERGE_BASE>..HEAD`. For a defect, it is the commit that introduced
     the lines (`git blame`, `git log -L`). For a new test, a guard, or a doc fix of code of the
     branch, it is the commit of the feature that the fix completes.
   - With a target, stage only that fix, run `git commit --fixup=<sha>`, and fold it at once
     with `GIT_SEQUENCE_EDITOR=: git rebase -i --autosquash <MERGE_BASE>`. If the fix spans
     several commits, split it into one fixup per commit when each part makes sense alone;
     else target the commit of its main part.
   - Make a normal commit only if the fix corrects code that is older than the range, or if it
     fits no commit of the range. Never force a fix into a commit where it does not fit, and
     never stop because a fix cannot be amended: fall back to a normal commit and go on.
   - One fixup or one commit per independent fix. Never stage an unrelated change into a fixup.
4. Conflicts. Fold each fixup before you start the next fix, so a conflict always involves the
   top commit. If the rebase stops on a conflict, resolve it and run
   `git rebase --continue`. Only if the resolution would change the meaning of a later commit:
   run `git rebase --abort`, turn the fixup into a normal commit with
   `git commit --amend -m "<message>"`, and say why in the final message. Never rewrite a commit
   outside that range. Never use `git stash` (the stash stack is shared).
```

Commit rules for slice mode:

```
3. Worktree. Other agents apply other findings of this group at the same time, each in its own
   git worktree. Your worktree is `<WORKTREE>`. Do every read of code, every edit, every check,
   and every git command in `<WORKTREE>`: use absolute paths and `git -C`, not `cd`. Read each
   file of the worktree with the Read tool before you edit it. The report file is
   the one exception: edit it at the absolute path you were given. Never edit a source file in
   the main checkout. Fix only the files that your findings need: a different agent owns each
   other file. If a fix needs a file outside your findings, do not apply it; mark the finding
   `skipped(needs <file>, outside the slice)`. The worktree has no installed dependencies. If
   a check needs them, install them in the worktree first with the lockfile-only command of
   the project, for example `pnpm install --frozen-lockfile --prefer-offline` or `npm ci`.
4. Commit placement. Amend first: a fix of code that this branch adds goes into the commit that
   it belongs to. A new commit is the fallback.
   - Find the target in `<MERGE_BASE>..HEAD`. For a defect, it is the commit that introduced
     the lines (`git blame`, `git log -L`). For a new test, a guard, or a doc fix of code of the
     branch, it is the commit of the feature that the fix completes.
   - With a target, stage only that fix and run `git commit --fixup=<sha> -m "<message>"`.
     Write `<message>` as a complete, normal commit message for the fix. If the fix spans
     several commits, split it into one fixup per commit when each part makes sense alone;
     else target the commit of its main part.
   - Make a normal commit only if the fix corrects code that is older than the range, or if it
     fits no commit of the range. Never force a fix into a commit where it does not fit, and
     never stop because a fix cannot be amended: fall back to a normal commit and go on.
   - One fixup or one commit per independent fix. Never stage an unrelated change into a fixup.
   - Do NOT run `git rebase`. Leave each `fixup!` commit in place. The orchestrator folds the
     fixups after all agents finish. Never use `git stash` (the stash stack is shared). Do not
     remove the worktree and do not change its branch.
```

Replace `<WORKTREE>` with the absolute path of the worktree of the slice.

### Phase 2: after each group

1. Print a short summary of the group for the user, not the final message of each agent:
   the counts per status, one line for each fix that matters (a bug, a safety or money point,
   a behavior change), and each check that failed. Put anything particularly important on its
   own line: a safety invariant, a behavior change, a finding left open, a defect outside the
   set. In slice mode, print only the problems that `integrate-slices.sh` reports. Keep the
   decisions of the agents for the final summary. If the user asks for the full messages,
   print them verbatim.
2. Verify the branch state:
   - `git status --porcelain` shows only untracked files.
   - `git log --format=%s <MERGE_BASE>..HEAD | grep -c '^fixup!'` prints `0`.
   - `git worktree list` shows no `cr-apply-g<N>-s<K>` worktree.
   - `git rev-list --count <MERGE_BASE>..HEAD` grew only by the normal commits that the agents
     and you kept, each with its reason.
   - Each finding ID of the group has a `- **Status:**` line in the report. If a line is
     missing, add it from the final message of the agent.
3. If a check fails, set the group's row to `failed(<reason>)`, stop, and report. Do not start
   the next group.
4. Otherwise set the group's row in `## Fix plan` to `done` and start the next `open` group.

### Final summary

When no `open` group remains, or when a `--group` run finishes its group, report:

- counts per status: fixed, skipped, n/a, failed,
- the amended commits, and each new normal commit with its reason,
- `git rev-list --count <MERGE_BASE>..HEAD` at the start and at the end,
- the backup branch name, and the command to restore it:
  `git reset --hard <backup-branch>`,
- one line `Agents: implementer on <model>, effort <effort>`. Write `default` for a value that
  you did not pass. Use only this line format for the model and the effort of the agents,
- a `## Decisions I made for you` section, last: every decision entry of every agent, in group
  order, with the marked smaller, safe options first, and each `skipped` finding as a decision
  to leave it for later. Leave out the `Rejected:` text of each entry. Do not ask the user
  about any of them.

### Rules

- Never push. Never open a pull request. The user validates and pushes.
- Never rewrite a commit that is in the base branch. Never rewrite a pushed commit of the
  branch unless the user says so.
- A fix that you make yourself (a build failure after an integration, a check that fails)
  follows the commit placement rule of the agents: amend first, a new commit as the fallback.
- Never use bare `git stash`.
- Never run two agents in the same checkout at the same time. Parallel agents use one worktree
  each.
- The report file stays untracked. Do not commit it, stage it, or add it to `.gitignore`.
