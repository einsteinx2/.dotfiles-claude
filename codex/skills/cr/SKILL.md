---
name: cr
description: Single-pass code review of the current branch + uncommitted changes. Starts one review agent in a fresh context; the agent spawns no further agents. Supports --fix with amend preference.
---

Start one review agent and relay its report. Do not review the code yourself.

The text after `$cr` in the message of the user holds the arguments: an optional `--fix`, an optional `--report-in-message`, and an optional scope.

1. Start one review agent with a fresh context, not with the history of this session. The agent uses the model and the reasoning effort of this session. Its prompt holds:
   - "Read `reviewer.md` in the directory of this skill and follow it." Give the absolute path of `reviewer.md`.
   - The arguments other than `--report-in-message`, verbatim.
   - The absolute path of the current working directory.
2. If this session cannot start an agent, read `reviewer.md` and do the review yourself in this session.
3. Wait for the report. Until the reviewer reports, do not edit a file and do not run a git command that writes in this checkout.
4. If `--report-in-message` is present, a caller writes your final message to a file and reads it. Your final message is the report of the reviewer, verbatim, and nothing else, with one change: write its first line as `Model: REVIEWER_PLACEHOLDER`. The caller puts the model and the effort in its place. Do not follow the "Main session" lines: the caller follows them. Stop here.
5. Print `Reviewer: <model>, effort <effort>`. Take the model from the `Model:` line of the report. Write the reasoning effort of this session, or `unknown` if you cannot see it.
6. Follow the "Main session" lines at the end of the report.
