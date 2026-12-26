---
name: cr-deep-codex
description: Deep code review of the current branch + uncommitted changes, or of one component of the app as it is now, by the Codex CLI, a model of another family. Codex runs its own cr-deep skill, changes no code, and the script writes its report in the /cr-deep format to the repo root (untracked). It applies no fixes; /cr-apply applies the report. Pass --model / --effort to set the Codex model and reasoning effort; the default comes from the row codex-deep-reviewer of the role file, then from the Codex profile `review`.
disable-model-invocation: true
argument-hint: "[--model <codex model>] [--effort <level>] [scope | component <name>: <paths>]"
---

Run one Codex review and relay its result. Do not review the code yourself, and do not change a
file in the checkout. Codex runs its own skill `cr-deep` (`codex/skills/cr-deep` of this repo),
which holds the review instructions.

After a compaction of the conversation, read this file (`${CLAUDE_SKILL_DIR}/SKILL.md`) again, then
continue at the step that you were at. The script can still run in the background: do not start it a
second time.

Arguments: `$ARGUMENTS`

### Steps

1. Run `command -v codex`. If it prints nothing, stop. Tell the user to install the Codex CLI
   and run `codex login`.
2. Read the arguments:
   - `--model <model>` is a Codex model ID, for example `gpt-6.3-astra`. It is not a Claude
     alias. The role table of `agent-roles.md` does not apply: this skill starts no subagent.
   - `--effort <level>` is a Codex reasoning effort: `low`, `medium`, `high`, or `xhigh`.
   - With no `--model` or no `--effort`, take the missing value from the row
     `codex-deep-reviewer` of the section "Reviews by Codex" of the role file in your
     instructions. If the cell is empty or absent, pass nothing: the Codex profile `review`
     gives the value.
   - The rest is the scope. Pass the whole scope text with `--scope '<text>'`, and add the options
     of the first line that fits. With no scope, pass none of these options.
     - A diff (`git diff <sha> HEAD`, for example in round 2): `--diff <sha>`.
     - A count of commits ("the last 3 commits"): `--base HEAD~3 --commits-only`.
       `HEAD~3` counts a merge as one commit.
     - One commit ("review commit <sha>"): `--base <sha>~1 --head <sha>`. This also works for the
       first commit of the repository.
     - A base ("against main", "since <ref>"): `--base <ref>`.
     - A component of the app, not a change ("component scanner: internal/scan", "review the whole
       billing code"): `--component '<name>'` and one `--files '<git pathspec>'` for each path, from
       the root of the repository. If the user names no path, find the paths yourself. Leave tests and
       generated files out with `--files ':(exclude,glob)**/<pattern>'`. About 15,000 to 25,000 lines
       fit in one review: name a split if there is more. If `CR_DEEP_CODEX_SANDBOX` is
       `danger-full-access`, add `--findings-dir <dir>` outside the repository, with a `<dir>` that does
       not exist yet: a run that stops at the usage limit then keeps its findings.
     - Other text: no more options.

     `--diff` and `--head` leave the uncommitted changes out, as `--commits-only` does. If the text
     asks for these changes too, change the options:
     - A count of commits: leave out `--commits-only`.
     - A diff whose `<sha>` is an ancestor of `HEAD`: `--base <sha>` in place of `--diff <sha>`.
     - One commit that is `HEAD`: leave out `--head`.
     - Any other diff or commit: stop. Tell the user that one review cannot cover both, and that
       two reviews can.
3. Run the script in the background, with the Bash tool, `run_in_background: true`, and a
   timeout of 3600000:

   ```
   ${CLAUDE_SKILL_DIR}/../../scripts/codex-review.sh [--model <m>] [--effort <e>] [--base <ref> | --diff <ref>] [--head <ref>] [--commits-only] [--component '<name>' --files '<pathspec>'... [--findings-dir <dir>]] [--scope '<text>'] <absolute path of the working directory>
   ```

   An `xhigh` review takes 5 to 30 minutes. Until the script exits, do not edit a file and do
   not run a git command that writes in this checkout.
4. Tell the user how to follow the review live. Read the output file of the background task
   until it holds the `watch:` line (it comes in the first seconds), and wait up to one minute
   more for the `session:` line. Give the user the `watch:` command without the `watch: `
   prefix, and the session ID if it came. Then end your turn, or do work that changes nothing in
   this checkout. If the script exits before it prints the `watch:` line, go to step 5.
5. If the script prints `nothing to review`, say so and stop.
6. If the script exits with a non-zero status, report the exit status and the lines it printed.
   Do not run it again on your own. If the Codex skill is not linked, the script prints the
   commands that link it: give them to the user, and do not run them. The script puts only a
   complete report at the repo root, so `/cr-apply` does not pick up another one.
7. If the script succeeds, it ends with the lines `report:`, `log:`, `session:`, `model:`,
   `effort:`, and `resume:`. Read the report file up to the end of its `## Decisions` section.
   Do not read the findings.
8. If the script prints a `warning:` line, Codex changed the checkout, or the script could not
   check the working tree. Run `git status` and `git reflog -5`, and put the result first in the final message. Do not undo the change on
   your own.

### Final message

The final message holds, in this order:

1. The severity counts of the `## Summary` table, in one line.
2. The `## Overview` text of the report. Then one line for each part that got no full review or that
   Codex declined, if the metadata header of the report names one.
3. The line `Reviewer: Codex <model>, effort <effort>`, from the output of the script.
4. The report path, and this statement:

   > Report saved to `<path>`. No fixes were applied. To validate and apply the findings, run
   > `/cr-apply <path>`.

   If the checkout is on the default branch or a detached `HEAD`, or a tracked file has changes, add
   that `/cr-apply` first needs a clean topic branch that holds the reviewed code.

5. The command for follow-up questions to the same Codex session: the `resume:` line of the
   script, without the `resume: ` prefix. It keeps the profile and the sandbox of the
   review. If the script found no session ID, it prints no `resume:` line: leave this item out.
6. A `## Decisions I made for you` section with the entries of the report's `## Decisions`
   section: the finding ID, the choice in bold, and one sentence on why. Leave out the
   `Rejected:` text; it stays in the report file. Say that Codex made these decisions. Write
   "None" if the report has no decision.

Do not echo the findings, and do not suggest or start any fix.

### Rules

- Do not pass a sandbox or approval option to the script, and do not set
  `CR_DEEP_CODEX_SANDBOX`. The user sets that variable.
- Do not commit, stage, or delete the report file, and do not add it to `.gitignore`.
- Never push and never open a pull request.

### Setup

The script needs the Codex skill `cr-deep`, linked into `~/.agents/skills` (see the README).
It works with the default Codex config. Two optional settings in `$CODEX_HOME` (default
`~/.codex`) make the review better:

- In `config.toml`, above the first `[table]`:
  `project_doc_fallback_filenames = ["CLAUDE.md"]`. Codex then loads each `CLAUDE.md` as it
  loads an `AGENTS.md`.
- A file `review.config.toml`, the profile `review` that the script uses:

  ```toml
  model_reasoning_effort = "xhigh"
  ```

The script runs Codex with a read-only sandbox, also when the config or the profile gives more
access. Only the environment variable `CR_DEEP_CODEX_SANDBOX` changes it. With the value
`danger-full-access`, Codex can also run builds and tests to confirm a finding. Set it only on a
machine that isolates Codex in another way, for example in the `~/.zshenv` of a VM.
