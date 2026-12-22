---
name: cleanup-claude-rules
description: Review and clean up the CLAUDE.md files, the AGENTS.md files, and the rules files of the current repo, or the personal ones with --global. Verifies each fact against the repository, removes stale and unnecessary text, finds duplicates and contradictions, moves path-specific detail into path-scoped rules, splits a file that Claude Code cuts, and proposes plain wording for rules that push an older model, so that each session loads less text and no session misses a rule. Also reports the skills and agents that are over a limit. Claude does the mechanical work and asks the user to confirm judgement calls.
disable-model-invocation: true
argument-hint: "[rules-dir] [--global] [--dry-run]"
allowed-tools: Read, Grep, Glob, Edit(**/CLAUDE.md), Edit(**/CLAUDE.local.md), Edit(**/AGENTS.md), Edit(**/.claude/rules/**), Edit(~/.claude/CLAUDE.md), Edit(~/.claude/rules/**), Bash(wc:*), Bash(git status:*), Bash(git diff:*), Bash(git ls-files:*), Bash(git check-ignore:*)
---

Clean up the instruction files. An instruction file is a `CLAUDE.md` file, a `CLAUDE.local.md`
file, a rules file, or an `AGENTS.md` file that Claude Code reads. The cleanup has three goals:

- Remove each rule that is stale, not necessary, or in conflict with another rule.
- Make sure that Claude Code loads each file in full. It cuts a long file, and a session sees the
  rules after the cut only if Claude reads the rest of the file.
- Decrease the text that each session loads at launch, and keep each necessary fact.

You do most of the work. The user confirms the judgement calls, because the user can know things
that the repository does not show. Change instruction files only. Do not change application
code.

`/cleanup-memory` moves rules from the memories into the instruction files. If the user wants
both cleanups, `/cleanup-memory` runs first.

Arguments: `$ARGUMENTS`

- With no argument, clean up the instruction files of the current repo: each `CLAUDE.md`,
  `CLAUDE.local.md`, and `AGENTS.md` file, and each `.md` file below a `.claude/rules/` directory.
- If the arguments name a directory, also treat each `.md` file below that directory as a rules
  file. Use this for a repo that stores rules in another place.
- If the arguments include `--global`, clean up the personal files and not the repo:
  `~/.claude/CLAUDE.md` and each `.md` file below `~/.claude/rules/`. If `CLAUDE_CONFIG_DIR` is
  set, the files are in that directory and not in `~/.claude`.
- If the arguments include `--dry-run`, do steps 2 to 4, show the full proposal, and change no
  file.

### Rules for the whole run

- Before step 2, read `${CLAUDE_SKILL_DIR}/loading.md`. It says when each instruction file loads and
  which files Claude Code cuts. These facts drive each decision of the cleanup.
- After a compaction of the conversation, read this file, `loading.md`, and `wording.md` again.
- If an instruction file of the project gives rules for the instruction files themselves, read
  it first and obey it. Examples are a size limit, a file shape, and text that is not permitted.
- Use read-only commands to verify a fact. Do not push, check out a branch, or commit. Leave
  each edit in a repository as an uncommitted change.
- Never invent a fact and never change one without evidence. When you type a number, a port, or
  a path again, compare it with the source.
- If a file is a symlink, resolve it. The file that it points to is the file to edit, and it
  can be in another repository. Name that repository in the proposal and in the report.
- Do not edit an `AGENTS.md` that Claude Code does not read: it is for other tools.
- Do not write a hook or a skill. Propose it and let the user decide.
- If you are not sure about a rule, keep the rule and ask.
- If the files are already clean, say so and make no edit.

### Step 1: Make sure that each file has a backup

Skip this step for `--dry-run`.

- Run `git status` for the files. Git is the backup of a file that git tracks and that has no
  uncommitted change.
- Each other file needs a copy before its first edit: a file with uncommitted changes, a file
  that git does not track, a file that git ignores, and a file outside a repository.
- Copy such a file into `~/.claude/backups/cleanup-claude-rules-<YYYYMMDD-HHMMSS>/`. If
  `CLAUDE_CONFIG_DIR` is set, use its `backups/` directory. Keep the directory names of the file
  in the copy, so that two files of the same name stay apart.

### Step 2: Take inventory

Find each instruction file in the scope of the run. An untracked file and a file that git
ignores, such as `CLAUDE.local.md`, are also in scope.

- In a repository, run `git ls-files --cached --others` with the patterns `'*CLAUDE.md'`,
  `'*CLAUDE.local.md'`, `'*AGENTS.md'`, `':(glob)**/.claude/rules'`, and
  `':(glob)**/.claude/rules/**'`. Do not add `--exclude-standard`: with it, git leaves out each file
  that it ignores.
- Outside a repository, for example for `--global`, run `find -L <rules dir> -name '*.md'`.
  Keep the `-L` flag. A personal rules file is often a symlink, and without `-L`, find does not
  enter a symlinked directory and a `-type f` test drops a symlinked file. Use the Glob tool
  only if the session has it. A session on macOS or Linux usually does not have it.
- Git lists a symlink to a directory as one entry, without the files in it. Run the `find -L`
  command on each such entry, and on a directory argument.
- Add each file that an instruction file imports with `@path`, also through another import. Check its
  size, but edit it only if it is an instruction file itself.
- Leave out dependencies and submodules, for example `node_modules/`.

Read each file in full, also the end of a long one. Run `wc -l` for the line counts and `wc -m` for
the characters. For each file, record when it loads: at launch or on demand. Then record these
defects:

- A file that loads on demand and has more than 40,000 characters. Name the headings after the cut.
  This is the most important defect, because a session can miss those rules.
- A file that is near that limit (more than 30,000 characters), so that the next additions exceed it.
- A rules file with a frontmatter key that is not `paths`, for example `globs`.
- A `paths` pattern without quotes. YAML fails on a pattern that starts with `*` or `{`.
- A `paths` pattern of a project rule that matches no file. Check each pattern with
  `git ls-files --cached --others -- ':(glob)<pattern>'` in the directory that holds the `.claude/`
  directory of the rule, and translate it first:
  - Put `**/` before a pattern that has no slash, because Claude Code matches it at each depth.
  - Remove a slash at the start.
  - Check each alternative of a pattern such as `*.{ts,tsx}` as its own pattern.
- A `paths` pattern that matches almost every file, for example `**/*`. The rule then loads in
  almost every session.
- A `CLAUDE.md` file of more than 200 lines, or a file that exceeds a limit of the project.
  Look at the characters too, because long lines hide the size.
- A dense paragraph that holds a list of facts.
- A rule that is too vague to verify, for example "keep the files in order".
- Text that loads at launch and applies only to some files.
- Wording that was necessary only for an older model. Read `${CLAUDE_SKILL_DIR}/wording.md` for the
  signs and for the text that must stay as it is.

**Skills and agents: report only.** No other cleanup covers them, and they have limits too. Look at
each `.claude/skills/*/SKILL.md` and each `.md` file below `.claude/agents/` of the repo, also in
subdirectories, or with `--global` at the `skills/` and `agents/` directories beside the personal
`CLAUDE.md`. Use `find -L`, because they are often symlinks. Leave out skills that you did not get
from the user or the project, for example `skills/synced`. Do not edit them: a change of the text
changes what the skill does. Record for the report:

- A `SKILL.md` of more than 500 lines. The documentation tells you to move detail to other files.
- A `SKILL.md` of more than about 20,000 characters (5,000 tokens). When Claude Code compacts a
  conversation, it keeps only the first 5,000 tokens of each skill, and 25,000 for all skills
  together. So a long run loses the later steps, except if the start of the file says to read the
  file again after a compaction.
- A `description` plus `when_to_use` of more than 1,536 characters, in a skill without
  `disable-model-invocation: true`: by default, the list of skills cuts it.
- Agents that one session loads (the personal agents, and those from the working directory up to the
  root of the repo) with `description` fields of more than 15,000 tokens together (about 60,000
  characters): Claude Code shows a warning.
- A named file, script, flag, or skill that does not exist.

### Step 3: Verify each fact

A stale rule in a file that loads at launch steers each session wrong. Check each claim that a
search can check. Collect the evidence, because the user sees it in step 5 and in the report.

- **Named file, directory, function, command, script, flag, or environment variable:** confirm
  that it exists.
- **Named rules file or skill:** confirm that it exists and that a pointer to it is correct.
- **Status of work** ("the migration is in progress", "temporary until X"): compare it with
  the code and the git history.
- **Described structure or flow:** compare it with the code if the check is cheap.
- **Duplicate:** find the facts that two or more files state.
- **Conflict:** find the rules that disagree. Compare the files of the scope with each other.
  For a repo, also compare them with the personal files, but do not edit the personal files.

### Step 4: Put each rule in one class

The unit is one rule or one fact, not one file.

| Class    | Meaning                                                                          |
| -------- | -------------------------------------------------------------------------------- |
| Keep     | The rule is correct, necessary, and in the correct file.                         |
| Repair   | The rule is correct. The frontmatter, the format, or a pointer has a defect.     |
| Update   | Part of the fact changed, and you verified the new value.                        |
| Merge    | Two or more files state one fact.                                                |
| Move     | Only some files or one procedure need a rule that loads at launch, or the file is over the limit of the cut. |
| Shorten  | The rule uses more words than its facts need.                                    |
| Reword   | The rule is correct, but its wording is for an older model, and no exception of `wording.md` covers it. |
| Delete   | The rule is stale or not necessary.                                              |
| Conflict | Two rules disagree.                                                              |
| Ask      | You cannot decide from the evidence.                                             |

Signs of a Delete:

- It names a file, command, or flag that no longer exists, and no part of it still applies.
- It records completed work or history, and it does not guide later work.
- It repeats what one look at the code shows, for example a list of each file in a directory.
- It is general advice that Claude follows without the rule, for example "write clear code".

Signs of a Keep, even for an old rule:

- A safety rule, or a caution about a risky or irreversible action.
- A convention that the code alone does not show, or a correction that the user gave.
- A fact with a concrete value: a path, a port, a limit, an environment variable.
- A rule that the conventions of the project tell you to keep.

Signs of a Move, with the target:

- Detail of one subsystem that matters only for some files: a rules file with `paths`, or the
  `CLAUDE.md` file of that subdirectory if it has one.
- A topic of a file that is over the limit of the cut: a rules file of its own that loads in the same
  cases. For a `CLAUDE.md` of a subdirectory that no other file imports, that is a file in the
  `.claude/rules/` of that subdirectory. For a rules file with `paths`, give it the same `paths`.
  Move whole sections, and keep their text. Correct only a relative `@path`.
- A procedure of many steps: propose a skill.
- A rule that must hold without exception, and that a program can check: propose a hook.

The root `CLAUDE.md` keeps what each session needs: the project overview, the structure of the
repo, the conventions, the safety rules, and the pointers to the rules files.

### Step 5: Apply the changes

Hard evidence is the output of a command or the text of a file that proves the class. An
example is a search that shows that a named command no longer exists.

For a Merge and a Move, keep the fact in one file: the file with the narrowest scope that fits.
Leave a pointer of one line in the old place, unless the conventions of the project say
otherwise. Give a new rules file a name that describes it, and `paths` patterns in quotes. The target
of a Merge or a Move stays below 40,000 characters and below each limit of the project. A rules file
for one topic is best below 15,000, because several rules load for one source file.

Apply the changes in three tiers. If a change fits two tiers, use the higher tier. For example,
a Delete of a safety rule goes to Tier 3, even if it has hard evidence.

**Tier 1: apply without a question.** These changes lose no fact, or hard evidence and the
backup make them safe.

- Each Repair: rename `globs` to `paths`, add quotes, correct a pointer.
- Each Merge of the same fact, with a pointer.
- Each Move that keeps the text.
- A change of a dense paragraph into headers and bullets that keeps each value.
- Each other Delete that has hard evidence. Record the evidence for the report.

**Tier 2: confirm as one batch.** Show one table: the file, the rule, the proposed action, and
the evidence in one line. Use this tier for:

- Each Delete that has no hard evidence, for example a rule that is not necessary.
- Each Update, with the old value and the new value.
- Each Shorten and each Reword. Show the old text and the new text.
- Each Delete that `wording.md` proposes.
- Each Merge that rewrites the text.

Ask one question for the batch. The user approves all of it, or names the rows to exclude. Then
apply the approved rows.

**Tier 3: ask one at a time.** Use `AskUserQuestion`. Group up to four questions in one call.
Put your recommendation first, and state the evidence in the option description. Use this tier
for:

- Each Conflict. Ask which rule is correct, then correct or delete the other one. If the other
  rule is in a file outside the scope of the run, such as a personal file in a repo run, do not
  edit that file. Name the file and the rule in the report.
- Each Ask.
- Each Merge or Move that takes a rule out of an `AGENTS.md`. Other tools read that file and not the
  rules files.
- Each Delete, Shorten, Reword, or Move of a safety rule. A Move can make the rule load on
  demand, so a session that reads, writes, or edits no matching file does not see it.
- Each proposal of a skill or a hook. If the user rejects it, keep the rule.

### Step 6: Check the result

- The frontmatter of each rules file parses, and each `paths` pattern of a project rule
  matches a file.
- No file that loads on demand has more than 40,000 characters (`wc -m`), or the report puts that file
  first.
- No `CLAUDE.md` file has more than 200 lines, or the report says why one does.
- If the project has a check for its instruction files, it passes.
- Each fact that you merged or moved has one file that holds it.
- No edit breaks a convention of the project.
- `git diff --stat` shows instruction files only.

### Step 7: Report

Give a short report:

- One table: each file that changed, its lines and characters before and after, and when it loads.
- Each file that was over the limit of the cut before the run, and if it still is.
- The skills and agents that are over a limit or name something that does not exist.
- The count of lines that load at launch, before and after.
- The changes of each tier: repaired, merged, moved, shortened, reworded, updated, deleted.
- Each rule that Tier 1 deleted, with its evidence in one line.
- Each conflict and how the user resolved it.
- The proposals for a skill or a hook that are open.
- Each rule that you left as it is against a sign of step 4, and why.
- The edits that are uncommitted changes in a repository, because the user must commit them.
- The path of the backup, if step 1 made one.

Tell the user how to confirm the result: start a new session and run `/context all`, then read
the list "Memory files". `/memory` lists the instruction files too.

If the user changed to a new model since the last cleanup, also name `/doctor prompt-audit`. It is a
longer check of the wording that is part of Claude Code, and it only proposes changes.
