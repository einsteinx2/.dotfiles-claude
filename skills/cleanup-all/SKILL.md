---
name: cleanup-all
description: Run all cleanup jobs in one go - the memories, the CLAUDE.md and rules files, the skills, and the cleanup skills of the project. Parallel agents only look, then the user answers one list of questions, then the changes are made one job after the other. Use only when the user asks to run the cleanup jobs or a full cleanup, not for one of these jobs alone and never on your own initiative.
argument-hint: "[--project | --personal] [--dry-run] [job ...]"
---

Run the cleanup jobs of the user. Each job is a skill of its own, and its `SKILL.md` holds its rules. This
skill only decides the order, collects the questions, and gives one report.

After a compaction of the conversation, read `${CLAUDE_SKILL_DIR}/SKILL.md` again, then `table.md`,
`decisions.md`, and the proposals in the proposal folder (step 1), then the `SKILL.md` of the current job.
With no `decisions.md` yet, ask again for each answer that you no longer have.

Arguments: `$ARGUMENTS`

- With no argument, clean up the current project and the personal files.
- `--project` or `--personal`: only one of the two. A request in words ("only my personal files") counts
  the same.
- `--dry-run`: do steps 1 and 2 and items 1 and 2 of step 3, and change nothing. The user can apply the
  result later in the same session: see "Apply after a dry run".
- One or more names: only these jobs, for example `memory` or `skills`.

The scope limits each job too. With `--project`, job 1 moves no memory into a personal file: it keeps the
memory, and the report names it.

### The jobs

| Order | Job | Project | Personal |
| ----- | --- | ------- | -------- |
| 1 | `cleanup-memory` | The memory directory of this session | - |
| 2 | `cleanup-claude-rules` | The repo | `--global` |
| 3 | `cleanup-skills` | The repo | `--global` |
| 4 | Each project skill with the line `# cleanup-all: yes` in its frontmatter | The repo | - |

The order matters: job 1 moves rules into the instruction files, and a job of row 4 can move text into
them too. The skills of rows 1 to 3 are in the folders beside the folder of this skill. Find row 4 with
this command. Use a file only if the line is in its frontmatter, between the first two `---` lines:

```sh
find -L <root of the repo> \( -name .git -o -name node_modules -o -path '*/.claude/worktrees' \) -prune -o \
  -path '*/.claude/skills/*/SKILL.md' -exec grep -lE '^# cleanup-all: yes[[:space:]]*$' {} +
```

Most of these skills have `disable-model-invocation: true`, so do not call them with the Skill tool. Read
the `SKILL.md` and follow it. The request of the user for this skill is the request for each job. The Read
tool fills in no placeholder: `CLAUDE_SKILL_DIR` is the folder of that file, and `ARGUMENTS` is the
arguments of the job. If the text inserts the output of a shell command, run the command yourself only if
it just reads. Otherwise leave the job out, and say so in the report.

If the current directory is not in a repository, leave out the jobs of the project.

### Step 1: Prepare

1. Run `git status --porcelain` in each repository that a job can change, also the one that holds the
   personal files, if they are symlinks. Record the files that already have changes: they are the work of
   someone else, and the jobs leave them as they are. Say so in the report.
2. If the rules of the user ask for a worktree or a branch for a change, make it for the project before
   step 2, so that the agents read the files that you change later. Do the same for the repository that
   holds the personal files, if those rules ask for it there too: the jobs then read and change the files
   of that worktree. Otherwise edit a personal file at its real path. Make no worktree for `--dry-run`.
3. Make the proposal folder: a new folder `cleanup-all-<YYYYMMDD-HHMMSS>` in the scratchpad or the
   temporary directory.

### Step 2: Look, in parallel

Start one agent for each job and each of its columns, all in one message. If two project jobs have the
same name, put the folder above `.claude` into the `<job>` of each. The prompt of each agent holds:

- the absolute path of the `SKILL.md` of the job, what its placeholders stand for (see above), the scope of
  the run, the arguments for its column, and `--dry-run`. For a job that has no `--dry-run`: "find and
  propose, but change nothing";
- for job 1: "Do also the promotions, but change nothing: read `promotions.md` beside the `SKILL.md` of the
  job, choose the target of each one, and do items 1 to 3 of its steps (for a hook, only item 1). Put each
  promotion into the single questions, with the exact text, the file, and the position. For a hook, give
  what it checks and when it runs.";
- the absolute path of the working directory, and for job 1 of the memory directory: an agent can have
  another one;
- "Change no file, except your proposal file. You cannot ask the user: put each question into the
  proposal.";
- "Write the full proposal to `<proposal folder>/<job>-<column>.md`. Give each change a number, its tier,
  the file, the exact old text and the exact new text, and the evidence. Put changes that need no
  confirmation, the batch to confirm, and the single questions in three sections.";
- "Answer with the counts of each section, the three most important findings, and the path of the file."

If an agent fails, start it one more time. If it fails again, leave out its job and say so in the report.

### Step 3: Ask one time

Read each proposal file. Then:

1. Remove a change that two proposals make. If two proposals disagree on one text, make one question of
   them. A rule that job 1 moves and job 2 deletes is such a case.
2. Write `table.md` in the proposal folder: the scope and the jobs of the run, one numbered row for each
   change to confirm with its `<job>-<column>-<number>`, the single questions, and the count of the
   first-tier changes. For `--dry-run`, show it and stop. End with the path of the folder and with: "To
   apply it, say so in this session. You can leave out rows by number."
3. Show the numbered rows of `table.md`, over all jobs. Ask one question for them: all, or all except some
   rows. Then ask the single questions with `AskUserQuestion`, up to four in one call, the recommendation
   first.
4. If there is nothing to confirm, ask nothing.
5. Write `decisions.md` in the proposal folder before the first change. It has one line for each change:
   `<job>-<column>-<number>`, then `first tier`, `approved`, or `rejected`, then `open`. If an answer
   changes the proposed text, the file, or the position, add the new one. In step 4, replace `open` by
   `applied` or `left out` at once after each change.

**Make only a change that the skill of the job puts in its first tier, or that `decisions.md` marks as
approved.** Each other change is a new question, up to the end of the run, also if it corrects a failed
check, fixes a review finding, or gives an approved change another text, file, or position. Never lower
the tier of a change.

### Apply after a dry run

If the user asks to apply the result of a dry run of this session, do not search again:

1. Read `table.md` and each proposal file. If one of them is gone, do the dry run again with the same scope,
   show the new table, and stop. An answer to the old table does not count for the new one.
2. Do items 1 and 2 of step 1 now, because the dry run made no worktree. A proposal names the path that
   its agent read: make the change in the same file of the worktree.
3. Go on with item 3 of step 3, with the same row numbers. "All", or "all except 4 and 7", in the request is
   the answer for the numbered rows: do not ask for it again. It answers no single question. Ask each of
   those as usual, with the exact text, the file, and the position, if its job wants them shown. A plain
   "apply it" starts the run and confirms no row.
4. Do steps 4 and 5. A change whose old text is gone, or whose evidence no longer holds, is left out and
   named in the report.

In a new session, run the skill again.

### Step 4: Apply, one job after the other

Do the jobs in the order of the table, yourself and not in agents. For each job:

1. Do its backup step.
2. Before each change, check that the old text is still there: an earlier job can have moved it. If it
   moved, find the tier of the change again for the new place (see the rule of step 3). If its evidence no
   longer holds, leave the change out and name it in the report.
3. Handle each answer as the job says, also a rejection: `cleanup-memory` marks a memory that the user
   keeps.
4. Do the check step of the job. If a check fails because the user rejected a change, leave it and name it
   in the report. Correct each other failure before the next job, by the rule of step 3.

### Step 5: Report

Give one report, not one for each job:

- One table: the job, the files that changed, and the size before and after.
- What each job deleted, one line for each, with the evidence.
- What still needs the user: open proposals, a skill or a file that is still over a limit, a skill whose
  first run the user should watch.
- The changes that you left out, with the reason, each check that still fails, and a job that did not run.
- Each repository that has uncommitted changes, and the path of each backup with the command that restores
  it.

The jobs do not commit. After the report, follow the rules of the user for a finished change, for example a
commit and a review. Limit them to the files that the cleanup changed, also if a skill such as `/commit`
takes all changes by default. If there are no such rules, leave the changes uncommitted.
