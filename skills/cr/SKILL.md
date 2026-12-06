---
name: cr
description: Single-pass code review of the current branch + uncommitted changes. Starts one reviewer agent in a fresh context; the reviewer spawns no further agents. Supports --fix with amend preference, and --model / --effort for the reviewer.
disable-model-invocation: false
argument-hint: "[--fix] [--model <alias>] [--effort <level>] [scope]"
---

Start one review agent and relay its report. Do not review the code yourself.

Arguments: `$ARGUMENTS`

1. Find the model and the effort for the role `reviewer`. Find each of the two separately. Use
   the first source that gives a value: `--model` or `--effort` in the arguments; an instruction
   of the user in this conversation; the row `reviewer` of the role table of the user; no value.
2. Call the Agent tool once with `subagent_type: cr-reviewer`. Pass `model` and `effort` only if
   step 1 gave a value. Never use `subagent_type: "fork"`. The prompt holds the other arguments,
   verbatim, and the absolute path of the current working directory.
3. If the agent type `cr-reviewer` is not available, use `general-purpose`. Start the prompt
   with: "Read `${CLAUDE_SKILL_DIR}/../../agents/cr-reviewer.md` and follow it."
4. Wait for the report. Until the reviewer reports, do not edit a file and do not run a git
   command that writes in this checkout. If the agent runs in the background, end your turn or
   do work that changes nothing in this checkout, until the report arrives.
5. Print `Reviewer: <model>, effort <effort>`. Take the model from the `Model:` line of the
   report. Write `default` for an effort that you did not pass. This line replaces the
   `Agents:` line of the role rule; do not print both.
6. Follow the "Main session" lines at the end of the report.
