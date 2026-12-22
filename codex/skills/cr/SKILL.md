---
name: cr
description: Single-pass code review of the current branch + uncommitted changes. Typed in a Codex session, it starts one review agent in a fresh context. Called by a script with --report-in-message, it reviews in this session and starts no agent. Supports --fix with amend preference.
---

The text after `$cr` in the message of the user holds the arguments: an optional `--fix`, an optional `--report-in-message`, and an optional scope.

If `--report-in-message` is present, follow "Called by a script". Otherwise, follow "Typed in a Codex session".

### Called by a script (`--report-in-message`)

A script started this session for the review only. This session has no other context, so an agent adds tokens and gives no benefit. Start no agent.

1. Read `reviewer.md` in the directory of this skill and follow it. The arguments other than `--report-in-message` are its arguments. The checkout is the current working directory.
2. A caller writes your final message to a file and reads it. Your final message is the report that `reviewer.md` asks for, and nothing else, with one change: write its first line as `Model: REVIEWER_PLACEHOLDER`. The caller puts the model and the effort in its place. Do not follow the "Main session" lines: the caller follows them.

### Typed in a Codex session

Start one review agent and relay its report. Do not review the code yourself: the agent keeps the review out of the context of this session.

1. Start one review agent with a fresh context, not with the history of this session. The agent uses the model and the reasoning effort of this session. Its prompt holds:
   - "Read `reviewer.md` in the directory of this skill and follow it." Give the absolute path of `reviewer.md`.
   - The arguments, verbatim.
   - The absolute path of the current working directory.
2. If this session cannot start an agent, read `reviewer.md` and do the review yourself in this session.
3. Wait for the report. Until the reviewer reports, do not edit a file and do not run a git command that writes in this checkout.
4. Print `Reviewer: <model>, effort <effort>`. Take the model from the `Model:` line of the report. Write the reasoning effort of this session, or `unknown` if you cannot see it.
5. Follow the "Main session" lines at the end of the report. If your instructions do not hold the rule `workflow.md`, list each entry of "Deliberately not fixed" in the summary, and put each entry with `Issue:` first, under `## Open bugs`.
