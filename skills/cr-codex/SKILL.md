---
name: cr-codex
description: 'Single-pass code review of the current branch + uncommitted changes by the Codex CLI, a model of another family; then, if the report has a finding, one Claude agent checks each finding and fixes the valid ones. Codex runs its own cr skill, a mirror of /cr. The review step of workflow.md follows this file in place of /cr --fix when the role file of the computer says "Review after each change: Codex". With --fix, Codex applies the fixes itself, which needs CR_DEEP_CODEX_SANDBOX=danger-full-access. Pass --model / --effort to set the Codex model and reasoning effort; the default comes from the row codex-reviewer of the role file, then from the Codex profile `review`.'
disable-model-invocation: true
argument-hint: "[--fix] [--model <codex model>] [--effort <level>] [scope]"
---

Run one Codex review. If it has findings, start one Claude agent that fixes them. Do not review the
code yourself, and do not change a file in the checkout. Without `--fix`, do not read the report
of Codex: the fix agent reads it. Codex runs its own skill `cr` (`codex/skills/cr` of this repo).
The script starts a Codex session for the review only, so that session does the review itself,
with no agent. It follows `codex/skills/cr/reviewer.md`, the Codex version of
`agents/cr-reviewer.md`. The fix agent keeps the report and the fixes out of
the context of this session, as the agent of `/cr --fix` does.

After a compaction of the conversation, read this file (`${CLAUDE_SKILL_DIR}/SKILL.md`) again, then
continue at the step that you were at. The script, the fix agent, or the Claude reviewer of the section
"If Codex cannot review" can still run in the background: do not start it a second time.

Arguments: `$ARGUMENTS`

### Steps

1. Run `command -v codex`. If it prints nothing, tell the user to install the Codex CLI and run
   `codex login`, and go to "If Codex cannot review".
2. Read the arguments:
   - `--fix` lets Codex apply the fixes and commit them. Pass it on as `--fix`. Then no Claude
     agent starts.
   - `--model <model>` is a Codex model ID, for example `gpt-6.3-astra`. It is not a Claude
     alias, and it does not apply to the fix agent.
   - `--effort <level>` is a Codex reasoning effort: `low`, `medium`, `high`, or `xhigh`. It
     does not apply to the fix agent.
   - With no `--model` or no `--effort`, take the missing value from the row `codex-reviewer`
     of the section "Reviews by Codex" of the role file in your instructions. If the cell is
     empty or absent, pass nothing: the Codex profile `review` gives the value.
   - The rest is the scope. Pass the whole scope text with `--scope '<text>'`, and add the options
     of the first line that fits. With no scope, pass none of these options.
     - A diff (`git diff <sha> HEAD`, for example in round 2): `--diff <sha>`.
     - A count of commits ("the last 3 commits"): `--base HEAD~3 --commits-only`.
       `HEAD~3` counts a merge as one commit.
     - One commit ("review commit <sha>"): `--base <sha>~1 --head <sha>`. This also works for the
       first commit of the repository.
     - A base ("against main", "since <ref>"): `--base <ref>`.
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
   ${CLAUDE_SKILL_DIR}/../../scripts/codex-review.sh --skill cr [--fix] [--model <m>] [--effort <e>] [--base <ref> | --diff <ref>] [--head <ref>] [--commits-only] [--scope '<text>'] <absolute path of the working directory>
   ```

   Until the script exits, do not edit a file and do not run a git command that writes in this
   checkout.
4. Tell the user how to follow the review live. Read the output file of the background task
   until it holds the `watch:` line (it comes in the first seconds). Give the user the `watch:`
   command without the `watch: ` prefix. Then end your turn, or do work that changes nothing in
   this checkout. If the script exits before it prints the `watch:` line, go to step 5.
5. If the script exits with status 0 and prints `nothing to review`, say so and stop.
6. If the script exits with a non-zero status, report the exit status and the lines it printed.
   Start no fix agent. If the Codex skill is not linked, or
   `--fix` needs another sandbox, the script says so: give its text to the user, and do not
   change the setup. With `--fix`, Codex can have committed fixes before it failed: also run
   `git status` and `git log --oneline -10`. Then go to "If Codex cannot review".
7. If the script prints a `warning:` line, Codex changed the checkout in a report-only run, left
   the branch in a `--fix` run, or the script could not check the working tree. Run `git status` and `git reflog -5`, and put the result
   first in the final message. Do not undo the change on your own, and start no fix agent.
8. If the script succeeds, it ends with the lines `report:`, `log:`, `session:`, `model:`,
   `effort:`, and `resume:`. Note the path of the `report:` line.
9. With `--fix`: read the report file. It is the handoff report of the Codex reviewer, with the
   fixes of Codex. Run `git status` and `git log --oneline -10` to see the commits of Codex. Go
   to "Final message".
10. Without `--fix`: check for findings. Do not read the report file. Run one command:
    `grep -n -A 3 -E 'Deliberately not fixed|Notes' <report file>`.
    - If the section "Deliberately not fixed" and the section "Notes" each exist, and the first
      line with text under each heading is `None`, the report has no finding. Start no fix
      agent. Go to "Final message".
    - In each other case, start the fix agent. This covers a missing heading or other text.
11. Start the fix agent.
    - Find the model and the effort for the role `implementer`. Find each of the two
      separately. Use the first source that gives a value: an instruction of the user in this
      conversation; the row `implementer` of the role table of the user; no value. The
      arguments `--model` and `--effort` of this skill are for Codex: never pass them to the
      agent.
    - Call the Agent tool once with `subagent_type: cr-codex-fixer`. Pass `model` and `effort`
      only if the step above gave a value. Never use `subagent_type: "fork"`. The prompt holds
      the absolute path of the report file, the absolute path of the current working directory,
      and the scope: the scope text and the options `--base`, `--diff`, `--head`, and
      `--commits-only` that you passed, if any.
    - If the agent type `cr-codex-fixer` is not available, use `general-purpose`. Start the
      prompt with: "Read `${CLAUDE_SKILL_DIR}/../../agents/cr-codex-fixer.md` and follow it."
    - Wait for the report of the agent. Until it reports, do not edit a file and do not run a
      git command that writes in this checkout. Then go to "Final message".

### If Codex cannot review

A change never goes without its review because Codex failed, for example when its usage limit is
reached. Take the first case that fits:

1. **With `--fix`:** stop. The user asked for the fixes of Codex, and it can have made some of them.
   Say that the change has no complete review.
2. **The checkout can have changed:** the script printed its own `warning:` line about it (not a line of
   the Codex log that it quotes), or it timed out or was stopped, so it compared nothing. Stop. Say first
   that the change has no review yet, and what to look at.
3. **The script refused the scope before Codex started,** for example an unknown base: correct the
   options of step 2 and run the script one more time. If you cannot, say that the change has no review.
4. **Each other failure:** Claude does the review. Invoke the skill `/cr` with `--fix` and the same scope
   text. Pass no `--model` and no `--effort`: the values of this skill are Codex values, and `/cr` takes
   those of the role `reviewer`. Start the final message with one line: `Codex could not review
   (<reason>), so Claude did.` Then follow the final message of `/cr`, not the section below.

This counts as the same review round. Try Codex again at the next review. Change no setting.

### Final message

1. Print `Reviewer: Codex <model>, effort <effort>`, from the output of the script.
2. If no fix agent started because the report has no finding, print `Codex found nothing to
   fix.` and go to item 4.
3. Without `--fix`, print `Agents: implementer on <model>, effort <effort>`. Take the model from
   the `Model:` line of the report of the agent. Write `default` for an effort that you did not
   pass. Then follow the "Main session" lines at the end of the report of the agent. With
   `--fix`, follow the "Main session" lines at the end of the report of Codex, and say that
   Codex made the decisions of the report.
4. Give the command for follow-up questions to the same Codex session: the `resume:` line of the
   script, without the `resume: ` prefix. If the script printed no `resume:` line, leave this
   item out.

### Rules

- Do not pass a sandbox or approval option to the script, and do not set
  `CR_DEEP_CODEX_SANDBOX`. The user sets that variable.
- Never push and never open a pull request.

### Setup

The setup of `/cr-deep-codex` applies (see the README). In addition, link the Codex skill `cr`
into `~/.agents/skills`. `--fix` needs `CR_DEEP_CODEX_SANDBOX=danger-full-access`, because the
other sandboxes keep `.git` read-only. Set it only on a machine that isolates Codex in another
way, for example in the `~/.zshenv` of a VM.
