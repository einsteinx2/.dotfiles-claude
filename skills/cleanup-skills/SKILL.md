---
name: cleanup-skills
description: Review and clean up the skills and the agents of the current repo, or the personal ones with --global. Finds each SKILL.md that is too long to survive a compaction and moves its detail into side files, corrects stale pointers, and shortens long text, without a change of what the skill does. Claude does the mechanical work and asks the user to confirm judgement calls.
disable-model-invocation: true
argument-hint: "[skill-name ...] [--global] [--dry-run]"
---

Clean up skills and agent files. The cleanup has two goals:

- Each `SKILL.md` is short enough that Claude Code keeps all of it after a compaction.
- Each statement in it is still true.

**A skill does the same after the cleanup as before.** Its text is its behavior, so treat each step, each
condition, and each limit as code. A change of the behavior is a proposal for the user.

After a compaction of the conversation, read `${CLAUDE_SKILL_DIR}/SKILL.md` again.

Arguments: `$ARGUMENTS`

- With no argument, clean up each `.claude/skills/*/SKILL.md` and each `.md` file below `.claude/agents/`
  of the current repo, also in subdirectories.
- `--global`: the personal ones instead, in `skills/` and `agents/` of `~/.claude`, or of
  `CLAUDE_CONFIG_DIR` if it is set.
- One or more names: only these skills.
- `--dry-run`: do steps 2 and 3, show the full proposal, and change no file.

### Limits

These facts agree with the Claude Code documentation of December 2026
(`https://code.claude.com/docs/en/skills`).

- **After a compaction**, Claude Code keeps the first 5,000 tokens of each skill, and 25,000 for all
  skills together, the newest first. It does not keep a side file that Claude read. 5,000 tokens are
  about 18,000 characters: that is the limit. Less than 10,000 is the aim.
- A line `# size-limit: <characters> <reason>` in the frontmatter sets another limit. The user chose it:
  up to that number, leave the skill as long as it is.
- By default, Claude Code cuts `description` plus `when_to_use` after 1,536 characters. A skill with
  `disable-model-invocation: true` does not use this space.
- Two numbers are advice, and not a reason for a split: a `SKILL.md` has less than 500 lines, and the
  names and `description` fields of the agents that one session loads have less than 15,000 tokens
  together, about 60,000 characters. Above that, Claude Code shows a warning and still loads each agent.

### Rules for the whole run

- Edit only a skill that the user or the project wrote. Leave out synced and plugin skills, for example
  `skills/synced`.
- Skills are often symlinks. Search with `find -L`, resolve each link, and name the repository that
  holds the file in the proposal and in the report.
- Do not commit, push, or change a branch. Leave each edit in a repository as an uncommitted change.
- If you are not sure that two texts mean the same, keep the old text and ask.
- If the skills are already clean, say so and make no edit.

### Step 1: Backup

Skip this step for `--dry-run`. Git is the backup of a file that it tracks and that has no uncommitted
change. Copy each other file into `backups/cleanup-skills-<YYYYMMDD-HHMMSS>/` of the config folder before
its first edit, with its directory names.

### Step 2: Inventory

Read each skill in full, with its side files, and each agent file. Record the characters (`wc -m`) and
the lines. Record:

- A `SKILL.md` over a limit above, or over 15,000 characters: the next additions put it over the limit.
- The sum of the names and the `description` fields of the agents that load together: the personal ones,
  and those from the working directory up to the root of the repo. Of two with the same name, only the one
  nearest to the working directory loads. Say that agents of plugins and other sources are not counted.
  Count both groups in each run, but edit only the files in its scope.
- A file, script, flag, command, skill, or section that the text names and that does not exist.
- A side file that no step names, or a step that does not say when to read its side file.
- A skill that reads side files or runs long, with no line that says what to read after a compaction.
- A placeholder in a side file: an argument, a variable such as `CLAUDE_SKILL_DIR`, or a shell command
  whose output Claude Code inserts. Claude Code fills it only in `SKILL.md`.
- Frontmatter that does not parse as YAML, for example a value that starts with `[` or holds `: ` and has
  no quotes.
- Two steps that disagree, or a skill that disagrees with a rule that loads in the same session.
- Text that repeats what another part of the skill says, or that Claude knows without it.
- Wording for an older model: read `wording.md` in the folder of the skill `cleanup-claude-rules`, beside
  the folder of this skill, for the signs and for the text that must stay.

### Step 3: Choose the change

For a skill that is too long, use the first change that is enough:

1. **Delete** what repeats, and what explains a thing that Claude knows.
2. **Move** to a side file what only one step or one case needs: the prompt of an agent, a template, a
   long table, one phase of a long run, a rare case. Move whole sections with their text.
3. **Shorten** a sentence that uses more words than its facts need.
4. **Split** into two skills, if the user runs the parts at different times.

These stay in `SKILL.md`: the purpose, the arguments, the order of the steps, each safety rule, each rule
for the whole run, and for each side file one line that says when to read it and what it holds. Each
placeholder (see step 2) stays too. Only for `CLAUDE_SKILL_DIR`, moved text can say "the folder of this
file" instead.

### Step 4: Apply the changes

If a change fits two tiers, use the higher one.

**Tier 1, apply without a question:**

- Each Move that keeps the text, with the corrected pointers.
- A pointer or a name that a search proves wrong, if the correct one is certain.
- Quotes in the frontmatter, and the line for a compaction.

**Tier 2, confirm as one batch.** Show one table: the skill, the old text, the new text, the reason.

- Each Delete, Shorten, and change of the wording.
- Each change of a `description`: it decides when Claude uses the skill.

**Tier 3, ask one at a time** with `AskUserQuestion`, your recommendation first:

- Each change of what a skill does, and each pair of steps that disagree.
- Each Split, and each skill that stays over its limit. If the user wants it so long, add the
  `size-limit` line with the reason.
- Each change of a safety rule, of a question to the user, or of `allowed-tools`.

### Step 5: Check the result

- Compare the old text with the new files by a script: each old line is in a new file, or the report
  names it.
- Each pointer to a side file and to a section title resolves.
- No `SKILL.md` is over its limit. The program `skill-size.py`, in the `hooks/` folder of the repository
  that holds this skill, checks this for a list of files and folders. Give it the folder of each skill in the
  scope: for the whole personal `skills/` folder, it also reports the synced skills.
- The frontmatter parses. If the `claude` command exists, run `claude plugin validate --strict <folder>` on
  each real `skills/` and `agents/` folder that holds a changed file. It does not follow symlinks, so its
  warning about one is not a defect.
- If the skill has scripts with tests, or the project has a check for its skills, they pass.

### Step 6: Report

- One table: each skill that changed, its characters before and after, and its new side files.
- The changes of each tier, and each deleted text in one line.
- Each skill that is still over a limit, and why.
- The open proposals, and each file that has uncommitted changes, with its repository.
- The path of the backup, if step 1 made one.
- The skills whose steps changed place and that nobody ran since. Name them, so that the user can watch
  the first run.
