# .dotfiles-claude

**Explainer:** [einsteinx2.github.io/.dotfiles-claude](https://einsteinx2.github.io/.dotfiles-claude/)
shows how the workflow works and why.

This repo holds user-level Claude Code files: skills, rules, agents, and three hooks. `install.sh`
links each item into `~/.claude` and adds the hooks to `~/.claude/settings.json`. Your own
`CLAUDE.md`, skills, rules, and agents stay in place. The repo also holds two skills for the
Codex CLI, which you link yourself. See [The skills for Codex](#the-skills-for-codex).

## What you get

**Rules.** Claude Code loads each file in `~/.claude/rules/` in every session and every project.
The rules apply in addition to your own `~/.claude/CLAUDE.md`.

- `workflow.md`: after each change that you ask for, Claude commits the work with `/commit` and
  reviews it with `/cr --fix`. On a computer where you turn on reviews by Codex, it reviews with
  `/cr-codex` instead (see [Reviews by Codex](#reviews-by-codex)). It does at most two review
  rounds for each request, and round 2 covers only the fixes of round 1. A confirmed bug that
  matters and is too large to fix in the same work becomes an issue. If the project names no issue
  tracker, the bug comes first in the final report. The workflow never pushes and
  never opens a PR on its own. If you ask Claude to fix the CI failure of an open PR, it pushes
  the fix to the branch of that PR, with no second question. After each push to an open PR, it
  brings the title and the description of the PR up to date. Claude does each change in a
  worktree under `.claude/worktrees/`, and the main clone stays on `main`.
- `writing-style.md`: Claude writes for a reader who did not follow the work: the answer first, in everyday
  words, with no invented names, and with new technical terms explained.
- `ui-text.md`: Claude writes no explanations into the interface of an app. Labels, titles, and
  button names carry the meaning.
- `new-tests.md`: Claude proves each test that it adds or changes: it breaks the code on purpose in one or
  two ways, in an overlay or a copy of the project, and checks that the test fails. A slow test, for
  example a browser test, gets this proof only if it is new, with one break. For a bug fix, the new test
  must fail without the fix. The reviewers look for tests that cannot fail. `/cleanup-tests` does the same
  work for the tests that you already have.
- `bash-tool.md`: Claude changes and reads files with its file tools, not with a script or
  `sed` in a Bash command. Each Bash command runs one program on literal absolute paths. Such
  commands pass the permission check with no prompt. See
  [The hook for file edits in Bash](#the-hook-for-file-edits-in-bash).
- `skill-size.md`: Claude keeps each `SKILL.md` short, because Claude Code keeps only the start of a long
  skill after a compaction. A hook checks it. See
  [The hook for the size of a skill](#the-hook-for-the-size-of-a-skill).
- `empty-results.md`: before Claude says that something does not exist, it checks that the search worked. It
  hides no errors in such a command. A hook reminds it. See
  [The hook for empty results](#the-hook-for-empty-results).
- `zsh.md`: shell rules for the Bash tool. They apply only if the Bash tool runs zsh.
- `ios-simulators.md`: if [simslim](https://github.com/MobAI-App/simslim) is installed
  (`brew install mobai-app/tap/simslim`), Claude slims each Simulator device that an automated
  test uses. Without it, Claude uses plain `xcrun simctl`.
- `agent-roles.md`: each subagent call gets a role. You can set a model and an effort for each
  role. The rule also says how Claude gives implementation work to subagents: one bounded piece
  of work for each agent, and the review stays in the main session. See
  [Models and effort for subagents](#models-and-effort-for-subagents).

**Skills.** Type each skill as a slash command in Claude Code, for example `/commit`.

| Skill | What it does |
|-------|--------------|
| `/commit` | Splits the uncommitted work into logical, self-contained commits. |
| `/cr` | Starts one agent that reviews the current branch in one pass. `--fix` applies the fixes. `--model` and `--effort` set the model and the effort of the reviewer. |
| `/cr-deep` | Reviews the current branch with several parallel agents and writes a report file. Prints the counts by severity and a short overview of the important findings. `--model` and `--effort` set the model and the effort of the review agents. |
| `/cr-codex` | Starts a review of the current branch by the Codex CLI, in one pass, as `/cr` does. Then a Claude agent checks each finding and fixes the valid ones. With `--fix`, Codex does the fixes instead, if you give Codex full access. `--model` and `--effort` set the Codex model and its reasoning effort. See [Reviews by Codex](#reviews-by-codex). |
| `/cr-deep-codex` | Starts a review of the current branch by the Codex CLI, a model of another family. Codex writes a report file in the format of `/cr-deep`. It can also review a component of the app as it is now, with no change. `--model` and `--effort` set the Codex model and its reasoning effort. See [Reviews by Codex](#reviews-by-codex). |
| `/cr-apply` | Applies the findings of a `/cr-deep` or `/cr-deep-codex` report with up to 6 parallel fix agents. `--parallel` sets the number of agents. `--model` and `--effort` set the model and the effort of the fix agents. |
| `/pr-comments` | Addresses the open review comments on a pull request. It fixes the valid comments, pushes the fixes, replies to each comment, and resolves each thread. It is the only skill that pushes, and only to the pull request that you start it on. |
| `/ff-merge` | Rebases a topic worktree branch onto its feature branch, then fast-forwards the feature branch. |
| `/cleanup-memory` | Reviews and cleans the auto-memory folder of the current project, or of all projects with `--all`. Moves each rule that must always apply into a `CLAUDE.md` file or a rules file. |
| `/cleanup-claude-rules` | Reviews and cleans the `CLAUDE.md` files and the rules files of the current repo, or the personal ones with `--global`. Removes stale text, duplicates, and conflicts, moves path-specific detail into path-scoped rules, splits a file that Claude Code cuts because of its size, and proposes plain wording for a rule that pushes an older model. |
| `/cleanup-skills` | Reviews and cleans the skills and the agents of the current repo, or the personal ones with `--global`. Moves the detail of a skill that is too long into side files, and corrects stale pointers. The skill does the same as before. |
| `/cleanup-tests` | Reviews and cleans the existing tests of one package or folder. It breaks the code on purpose to find the tests that do not notice, then fixes, merges, or deletes them. It asks before it removes a test of something critical, for example money, login, or privacy. `/cleanup-all` does not run it. |
| `/speed-up-tests` | Makes one test suite finish sooner. It measures where the wait comes from, also from old CI runs, fixes one cause at a time, and measures again. It keeps a change only if it saves time and the tests still catch the same mistakes. `/cleanup-all` does not run it. |
| `/cleanup-all` | Runs the cleanup skills for the memories, the instruction files, and the skills: parallel agents look, you answer one list of questions, and then the changes follow one job after the other. Covers the project and the personal files, or one of them with `--project` or `--personal`. You can also say "run my cleanup jobs". |
| `/dotfiles-update` | Updates this repo and runs `install.sh`. |
| `/dotfiles-models` | Sets the model and the effort of the subagents, with two or three questions on one screen, or at once from a sentence. If the Codex CLI is installed, it also turns reviews by Codex on or off. `show` prints the current setup, `undo` takes back the last change, and `reset` removes the setup. |

The items depend on each other:

- `workflow.md` uses `/commit` and `/cr`. With reviews by Codex turned on, it uses `/cr-codex`
  in place of `/cr`.
- `/cr` starts the agent `cr-reviewer` (`agents/cr-reviewer.md`).
- `/cr-apply` reads the report of `/cr-deep` or `/cr-deep-codex`.
- `/cr-deep-codex` and `/cr-codex` run `scripts/codex-review.sh`, which runs the Codex CLI with
  the Codex skill `cr-deep` or `cr`.
- `/cr-codex` starts the agent `cr-codex-fixer` (`agents/cr-codex-fixer.md`) for the fixes.
- `/pr-comments` uses `/commit` and `/cr`. With reviews by Codex turned on, it uses `/cr-codex`
  in place of `/cr`.
- `/cleanup-all` reads the files of `/cleanup-memory`, `/cleanup-claude-rules`, and `/cleanup-skills`. It
  also runs each skill of the project that has the line `# cleanup-all: yes` in its frontmatter.
- `/cleanup-skills` reads `wording.md` of `/cleanup-claude-rules`.
- `/cleanup-tests` reads the rule of the project for test cleanup, if there is one
  (`.claude/rules/test-cleanup.md`). The rule names the critical tests and the accepted patterns.
- `/speed-up-tests` reads the rule of the project for test speed, if there is one
  (`.claude/rules/test-speed.md`). The rule names the timing tools and the limits of the machine.
- `/dotfiles-models` writes the role file from `examples/agent-roles.local.md`.

## Requirements

- macOS or Linux.
- `git` and `bash`. The bash 3.2 of macOS works.
- `python3` 3.8 or later, for `/dotfiles-models` and for the hooks (see
  [The hook for file edits in Bash](#the-hook-for-file-edits-in-bash)). On macOS, the Command
  Line Tools supply it together with `git`. Without `python3`, the script installs each other
  item and leaves the hooks out.
- Optional: the [Codex CLI](https://github.com/openai/codex), for `/cr-codex`, `/cr-deep-codex`,
  and the Codex versions of `/cr` and `/cr-deep`.
- Optional: the [GitHub CLI](https://cli.github.com) `gh`. `/pr-comments` needs it. The review
  skills use it to find the base branch of the open pull request.

## Install

```sh
git clone https://github.com/einsteinx2/.dotfiles-claude.git ~/.dotfiles-claude
~/.dotfiles-claude/install.sh
```

Then start a new Claude Code session.

Run the scripts as `./install.sh` or with their full path. Do not run them with `sh`, `zsh`, or
`source`, and do not pipe them to `bash`.

Keep the clone in place. The links and the hook entries are absolute paths into the clone. To move
the clone, run `install.sh --uninstall` in the old location, move the clone, and then run
`install.sh` again.

## Update

In Claude Code, type `/dotfiles-update`.

In a terminal, run:

```sh
~/.dotfiles-claude/update.sh
```

Both ways show the new commits and the skills and rules that change. Then they ask you to
confirm. After you confirm, the update fast-forwards the clone and runs `install.sh`. Start a new
Claude Code session to load the changes.

If the clone has no new commits, for example after a manual `git pull`, both ways still run
`install.sh`. Thus the links match the clone. Start a new Claude Code session to load the
changes.

`update.sh --check` shows the changes and stops. `update.sh --yes` applies them with no prompt.

## Models and effort for subagents

A subagent is a helper agent that Claude starts for one part of the work. With no setup, each
subagent uses the model of your session. This repo sets no model and no effort.

You can set other values in two personal files. Neither file is part of this repo.

- `~/.claude/settings.json`: a default for all subagents.
- `~/.claude/rules/agent-roles.local.md`: a role table for the exceptions, and the text that
  says when Claude gives work to subagents.

If `CLAUDE_CONFIG_DIR` is set, both files are in that folder instead of `~/.claude`.

`agent-roles.md` gives a role to each subagent call:

| Role | Work |
|------|------|
| `implementer` | Writes the code for `/cr-apply`, for the fixes of a `/cr-codex` review, or for one work item of a plan. |
| `reviewer` | Does the short review of `/cr` after each change. |
| `deep-reviewer` | Does one angle of a `/cr-deep` review. |

### Set the values with `/dotfiles-models`

In Claude Code, type `/dotfiles-models`. It asks its questions on one screen:

1. **Which model?** One model for all subagents: Opus (recommended), Sonnet, or Fable if your plan
   can offer it. The model of your session does not matter, so you can run the skill in a Haiku session.
2. **How thorough?**

   | Choice | Coding | Review of each change | Deep review |
   |--------|--------|-----------------------|-------------|
   | Save usage | medium | medium | medium |
   | Balanced | medium | high | high |
   | Thorough | high | high | xhigh |

3. **Who reviews each change?** Claude or Codex. The skill asks this only if the Codex CLI is
   installed. See [Reviews by Codex](#reviews-by-codex).

The recommended choice depends on your plan. In a test with 56 real problems, a review by Opus 5.6
found 14 on `medium` (9 minutes), 23 on `high` (14 minutes), and 27 on `xhigh` (39 minutes).

You can also say what you want. Then the skill asks nothing, and each other value stays:

```
/dotfiles-models reviews on high, deep reviews on xhigh
/dotfiles-models use Sonnet for coding
```

If you have no setup yet, the skill also asks for the model or the effort that your sentence does
not name. A sentence that names both needs no question: `/dotfiles-models use Opus, balanced`.

A plain request works too, for example "from now on, run the reviews on high".

- `/dotfiles-models show` prints the current setup and changes no file.
- `/dotfiles-models undo` takes back the last change. A second `undo` brings it back. If
  you edited the changed values by hand after that, `undo` stops and changes nothing.
- `/dotfiles-models reset` removes the setup. Each subagent then uses the model of your session.

The skill saves your choice at once and prints the old and the new values. It asks for a separate
"yes" only before Fable, which can cost extra money. It needs `python3`.

A new session loads the new values. The skill also sends them to each other open session on the
same computer. Such a session uses them for each subagent with a role that it starts after the
message. A subagent with no role can keep the old default until the session starts again. If you
remove a default, for example with `reset`, each subagent of an open session can keep it until then.
A subagent that runs at that time keeps its values. If you edit the files by hand, no session gets
a message: tell each open session, or start it again.

To run the tests of the script that writes the files:

```sh
python3 ~/.dotfiles-claude/skills/dotfiles-models/test_models.py
```

### Set the values by hand

**A default for all subagents.** Add the two variables to the `env` block of
`~/.claude/settings.json`. The effort variable needs Claude Code 2.1.315 or later.

```json
"env": {
  "CLAUDE_CODE_SUBAGENT_MODEL": "opus",
  "CLAUDE_CODE_SUBAGENT_EFFORT": "medium"
}
```

**A role table for the exceptions.** Copy the example, and then edit the table:

```sh
cp ~/.dotfiles-claude/examples/agent-roles.local.md ~/.claude/rules/agent-roles.local.md
```

An empty cell means "use the default". The file also says when Claude gives work to subagents.
`install.sh` never changes this file, because the file is not a link into the repo.

### Change the values for one session or one call

For one session, tell Claude in a sentence: "Use Haiku for the reviews in this session." The
sentence changes no file. For one skill call, add `--model <alias>` or `--effort <level>` to
the call. `/cr`, `/cr-deep`, and `/cr-apply` each accept both arguments, for example
`/cr --fix --model opus --effort high`. The order is: the skill argument, then your sentence,
then the role table, then the default for all subagents, then the model of the session.

Each `/cr` report starts with a line `Reviewer: <model>, effort <effort>`. The line shows the
values that the reviewer used. `/cr-deep` and `/cr-apply` print a line
`Agents: <role> on <model>, effort <effort>` with the values that they passed to their agents.

## Reviews by Codex

`/cr-deep-codex` and `/cr-codex` get a second opinion from a model of another family. Each runs
the Codex CLI, and Codex runs its own skill: `cr-deep` or `cr` (see
[The skills for Codex](#the-skills-for-codex)). Codex changes no code, except with
`/cr-codex --fix`. If Codex changes the checkout anyway, the script prints a warning.

- `/cr-deep-codex`: the script writes the report of Codex to a file
  `code-review-<branch>-<date>-<id>-codex.md` at the repo root, in the format of `/cr-deep`. Claude
  then validates each finding with `/cr-apply` before it fixes anything.
- `/cr-codex`: one Codex reviewer writes the handoff report of `/cr` to a file in the temp
  directory. The main session does not read it. A `grep` of the report shows if it has a
  finding. If it has none, no agent starts. Otherwise the main session starts one Claude agent,
  `cr-codex-fixer`, with the role `implementer`. The agent checks each finding against the code, fixes and commits
  the valid ones, and returns a short report. Thus Codex does the review, Claude writes the code,
  and the main session keeps a small context, as with `/cr --fix`.
- If Codex cannot do the review of `/cr-codex`, for example at its usage limit, Claude does it with
  `/cr --fix`, and the report says so. With `/cr-codex --fix`, or if the checkout changed during the run,
  the skill stops and says that the change has no review yet.
- `/cr-codex --fix`: Codex applies the fixes and commits them, and no Claude agent starts. This
  needs `CR_DEEP_CODEX_SANDBOX=danger-full-access` (see below), because the other sandboxes keep
  `.git` read-only. Without it, the script stops.

`/cr` and `/cr-deep` always use Claude. `/cr-codex` and `/cr-deep-codex` use Codex. Claude
never calls a Codex skill on its own.

**Turn on Codex for the review after each change.** The default is Claude, on each computer. To
use Codex on one computer, set it in the section "Reviews by Codex" of
`~/.claude/rules/agent-roles.local.md`, with `/dotfiles-models` or by hand:

```markdown
## Reviews by Codex

Review after each change: Codex

| Role                | Model | Effort |
|---------------------|-------|--------|
| codex-reviewer      |       | high   |
| codex-deep-reviewer |       | xhigh  |
```

- The line `Review after each change: Codex` makes the review step of `workflow.md` (and of
  `/pr-comments`) run the `/cr-codex` flow in place of `/cr --fix`. With `Claude`, or with no
  such line, it runs `/cr --fix`. A sentence in a session, for example "Review with Claude
  today", wins for that session.
- The rows hold Codex values, separate from the Claude roles: `codex-reviewer` for `/cr-codex`,
  and `codex-deep-reviewer` for `/cr-deep-codex`. The Codex effort levels are not the Claude
  levels. An empty cell uses the Codex profile `review`, then the config of Codex. A `--model`
  or `--effort` argument of the skill call wins.

Claude Code loads the file into each session, so a new session uses the change.

Set up Codex once:

1. Install the Codex CLI and run `codex login`.
2. Link the Codex skills `cr-deep` and `cr`, as
   [The skills for Codex](#the-skills-for-codex) shows. If a link is missing, the script stops
   and prints the commands.
3. Add this line to `~/.codex/config.toml`, above the first `[table]`. Codex then reads each
   `CLAUDE.md` of the project as it reads an `AGENTS.md`:

   ```toml
   project_doc_fallback_filenames = ["CLAUDE.md"]
   ```

4. Make the file `~/.codex/review.config.toml`. Both skills use this profile `review`:

   ```toml
   model_reasoning_effort = "xhigh"
   ```

The script runs Codex with a read-only sandbox, also when the config or the profile gives more
access. Only the environment variable `CR_DEEP_CODEX_SANDBOX` changes it. With the value
`danger-full-access`, Codex can also run builds and tests to confirm a finding, and
`/cr-codex --fix` can commit its fixes. Set it only on a machine that isolates Codex in another
way, for example in the `~/.zshenv` of a VM.

Each skill tells Codex to read `.claude/rules/<name>.md` when a `CLAUDE.md` names a rule. Thus
Codex follows the rules of the project with no copy of them for Codex.

To run the review in a terminal, with no Claude session:

```sh
~/.dotfiles-claude/scripts/codex-review.sh [--skill cr [--fix]] [--base <ref> | --diff <ref>] [--head <ref>] [--commits-only] [--effort <level>] [<dir>]
```

To review a component of the app as it is now, name it and its files:

```sh
~/.dotfiles-claude/scripts/codex-review.sh --component <name> --files <git pathspec> [--files <git pathspec>]... [--findings-dir <dir>] [--effort <level>] [<dir>]
```

With `--findings-dir`, each review agent of Codex writes each finding to a file in `<dir>` at once.
Thus a run that stops at the usage limit keeps what it found. This needs
`CR_DEEP_CODEX_SANDBOX=danger-full-access`, and a `<dir>` outside the repository that does not exist yet.

The script prints a `watch:` line at the start: a `tail -f` command for the log, which fills
while Codex works. Both skills give you this command too, so you can follow the review live.

To run the tests of the script, with a fake `codex` and a fake `gh`:

```sh
~/.dotfiles-claude/scripts/tests/codex-review/run-tests.sh
```

To run the tests of `skills/cr-apply/integrate-slices.sh`, the script that folds the fixes of
`/cr-apply`:

```sh
~/.dotfiles-claude/scripts/tests/integrate-slices/run-tests.sh
```

To run the tests of `update.sh`:

```sh
~/.dotfiles-claude/scripts/tests/update/run-tests.sh
```

### The skills for Codex

`codex/skills` holds the Codex versions of two Claude skills, also for use in a Codex session:

- `cr-deep`, the version of `/cr-deep`. It starts several review agents and writes a report that
  `/cr-apply` can read.
- `cr`, the version of `/cr`. If you type `$cr` in a Codex session, it starts one reviewer with
  a fresh context. If `/cr-codex` calls it, the Codex session that the script starts does the
  review itself, with no agent. The instructions of the reviewer are in
  `codex/skills/cr/reviewer.md`, the Codex version of `agents/cr-reviewer.md`. If you change the
  review rules in one of the two files, change the other too.

`install.sh` does not link them. Link them once:

```sh
mkdir -p ~/.agents/skills
ln -s ~/.dotfiles-claude/codex/skills/cr-deep ~/.agents/skills/cr-deep
ln -s ~/.dotfiles-claude/codex/skills/cr ~/.agents/skills/cr
```

Then start Codex in the repository with `codex -p review`, and type `$cr-deep` or `$cr`. You
can add `--fix` and a scope, for example `$cr-deep only the last 3 commits`. The review agents
use the model and the effort of the session.

By default, Codex runs only a few agents at the same time, and the others wait. To run up to 12,
add this to the end of `~/.codex/config.toml`. If the file already has an `[agents]` table, add
only the second line to that table:

```toml
[agents]
max_concurrent_threads_per_session = 12
```

In a Codex session, `$cr-deep` must be able to write the report to the repo root. `$cr` writes no
report file, and `/cr-deep-codex` and `/cr-codex` pass `--report-in-message`, so the script
writes the report.
If your Codex config gives no write access, add `-s workspace-write` to the command. That sandbox keeps
`.git` read-only, so Codex cannot commit in it. For `--fix`, use `-s danger-full-access`, which
turns the sandbox off.

## The hook for file edits in Bash

`bash-tool.md` tells Claude to change files with its Edit and Write tools. A rule is text, and
Claude does not always follow it. The hook `hooks/bash-edit-guard.py` enforces the part that a
program can check. `install.sh` turns it on, and each update keeps it on. It needs `python3`
3.8 or later.

The hook refuses a Bash command of one of these forms, and tells Claude which tool to use:

- `sed -i` (and `sed -I` of macOS), `perl -i`, and `awk -i inplace`, also behind `xargs` or
  `find -exec`.
- A script that `python3`, `node`, `bash`, or another interpreter reads from a heredoc.
- An inline script (`python3 -c`, `node -e`) that writes a file or has more than 10 lines.
- `cat > file <<EOF` and `tee file <<EOF`.
- `echo` or `printf` with a redirect to a file. A literal path in a temporary directory is
  permitted, for a log line.

The hook gives no answer for each other command, so your permission rules decide as before. It
permits a heredoc that a program reads as text, for example `git commit -F -` and
`gh pr create --body-file -`. It also permits a heredoc that a script reads as data, if the
script runs by its path or comes from `-c`, `-e`, or `-m`. It reads the command text only and
is not a security boundary: it does not check a script file that Claude runs by its path.

`install.sh` adds one entry for the hook to the `hooks.PreToolUse` list of
`~/.claude/settings.json`, with the matcher `Bash`. The script keeps each other key and each
other hook of the file. Before it changes the file, it copies the file to
`~/.claude/backups/dotfiles-claude/<timestamp>-<pid>/settings.json`. A later run changes nothing
if the entry is there. `install.sh --uninstall` removes the entry.

- An earlier version of the hook ran with `node` (`hooks/bash-edit-guard.mjs`). If
  `settings.json` holds that entry, the script replaces it with the new entry.
  `install.sh --uninstall` removes the entry of each version.
- If `python3` 3.8 or later is not installed, the script prints a note and adds no entry.
  Install `python3`, and run `install.sh` again. On macOS, the script does not run
  `/usr/bin/python3` if the Command Line Tools are not installed: that program then opens an
  install dialog.
- If `settings.json` is not valid JSON or is read-only, the script changes nothing in it,
  prints the reason, and exits with status 1.
- To turn the hook off and keep the other items, add `"CLAUDE_BASH_EDIT_GUARD": "off"` to the
  `env` block of `~/.claude/settings.json`. The entry stays, and the hook gives no answer.

Start a new Claude Code session to load the hook. To run the tests of the hook and of the
script that edits `settings.json`:

```sh
python3 -m unittest discover -s ~/.dotfiles-claude/hooks -p 'test_*.py'
```

## The hook for the size of a skill

When Claude Code compacts a long conversation, it keeps only the first 5,000 tokens of each skill. The
later steps of a longer skill get lost, with no message. The hook `hooks/skill-size.py` runs after each
edit of a `SKILL.md`, in any repository. If the file has more than 18,000 characters, the hook tells
Claude to shorten it or to move detail into a side file. The edit stays.

To permit a longer skill, add a line to its frontmatter, with the limit and the reason:

```yaml
# size-limit: 25000 I want the whole checklist in one file.
```

The line counts only with a reason, and with a number that has digits only.

To check skills by hand, give the script files or folders. It exits with status 1 if one is too long,
and with status 2 if it cannot read one:

```sh
python3 ~/.dotfiles-claude/hooks/skill-size.py ~/.claude/skills
```

`install.sh` adds the hook to the `hooks.PostToolUse` list of `~/.claude/settings.json`, in the same way as
the entry of the hook above.

## The hook for empty results

A command that failed with hidden errors looks like a search that found nothing. The hook
`hooks/empty-result.py` runs after each Bash command. If the command found nothing and hid errors, the hook
adds a note to the result: check that the command worked before you conclude anything from it.

The hook only adds this note. It never blocks a command, and it never asks you. It knows these forms:

| Command | What a failure looks like |
|---------|---------------------------|
| `git branch --list 'x*' 2>/dev/null \| head` | No output, and the exit code of `head` |
| `ls missing 2>/dev/null \|\| true` | No output, and success |
| `ls missing 2>/dev/null \|\| echo "not found"` | The text of the `echo` |
| `ls missing 2>/dev/null \| wc -l` | `0` |
| `make 2>&1 \| grep error` | No output: `grep` drops the message |

It says nothing about a command that prints other output too, about a program that prints nothing when it
works (`mkdir`, `grep -q`), and about a failure that Claude sees anyway, by its exit code.

`install.sh` adds the hook to the `hooks.PostToolUse` list, as the hook above.

## What install.sh does

The script is idempotent. Each run does these steps:

1. It links each skill, rule, and agent of the repo into `~/.claude/skills/`, `~/.claude/rules/`,
   and `~/.claude/agents/`.
2. If another item with the same name is already there, the script skips it and prints a
   warning. At the end, it exits with status 1.
3. It removes each link that points into the repo to an item that the repo no longer has.
4. It adds the entry of each hook to `~/.claude/settings.json`, if the entry is not there. See
   [The hook for file edits in Bash](#the-hook-for-file-edits-in-bash).

Without `--force`, the script changes a location only if the location is empty or holds a link
into this repo. In `settings.json`, it changes only the entries of the hooks. It never changes your
`~/.claude/CLAUDE.md`. The one exception is a link from an earlier version of this repo: the
script removes that link, because the rules replace it.

### Name conflicts

If you already have a skill or rule with the same name, for example your own `/commit`, the
script keeps your item and skips the item of this repo. You can then do one of these things:

- Rename or delete your item, and run `install.sh` again.
- Run `install.sh --force`. The script moves your item to a backup folder and links the item of
  this repo.
- Keep your item. In that case, `workflow.md` uses your `/commit` or `/cr`.

### Backups and restore

`--force` moves each conflicting item to
`~/.claude/backups/dotfiles-claude/<timestamp>-<pid>/`. Each run uses a new folder.

To restore an item, delete its link. Then move the item back from the backup folder. Example:

```sh
rm ~/.claude/skills/commit
mv ~/.claude/backups/dotfiles-claude/<timestamp>-<pid>/skills/commit ~/.claude/skills/
```

## Uninstall

```sh
~/.dotfiles-claude/install.sh --uninstall
```

The script removes each link that points into this repo, and the entry of each hook in
`settings.json`. It does not touch other items or the backups. If you linked the skills for
Codex, remove the links yourself: `rm ~/.agents/skills/cr-deep ~/.agents/skills/cr`.

## Add or delete an item

- To add a skill, make the folder `skills/<name>/` with a `SKILL.md` file. Then run
  `./install.sh`.
- To add a rule or an agent, add `rules/<name>.md` or `agents/<name>.md`. Then run
  `./install.sh`.
- To delete an item, delete it from the repo. Then run `./install.sh`.

## Other config folder

If `CLAUDE_CONFIG_DIR` is set, the scripts use that folder instead of `~/.claude`. The value must
be an absolute path.

## License

This repo is in the public domain. See `LICENSE`.
