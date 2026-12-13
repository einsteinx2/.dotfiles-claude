---
name: cr-deep
description: Thorough multi-agent code review of the current branch + uncommitted changes. Explicitly spawns specialized parallel reviewers for different angles. By default it applies NO fixes and saves a full-detail markdown report to the repo (uncommitted); pass --fix to apply fixes. Pass --model / --effort to set the model and the effort of the review agents (role deep-reviewer).
disable-model-invocation: true
argument-hint: "[--fix] [--model <alias>] [--effort <level>] [scope]"
---

You are performing a **thorough multi-agent code review**. You are the **orchestrator**. You run in the main session and dispatch the review agents from it.

### Instructions
- Spawn multiple specialized parallel sub-agents / finder angles to cover different aspects of the review thoroughly.
- Recommended angles (adapt as needed):
  - Correctness / logic bugs
  - Security issues
  - Regressions and edge cases
  - CLAUDE.md / project convention compliance
  - Performance or resource issues (if relevant)
  - Code duplication / dead code
- Add the block "Tool rules" of the rule `bash-tool.md` ("Subagents") to each agent prompt, verbatim. A command that breaks those rules stops the agent with a permission prompt.
- After the parallel agents return, synthesize the findings, deduplicate, and rank by severity/confidence.
- Do not skip the multi-agent fan-out — the point of this skill is thorough parallel coverage.

### Model and effort of the review agents
Each angle agent has the role `deep-reviewer`. Before the fan-out, find the model and the effort for this role. Find each of the two separately. Use the first source that gives a value:

1. `--model <alias>` or `--effort <level>` in the arguments of this skill call.
2. An instruction of the user in this conversation.
3. The row `deep-reviewer` of the role table of the user, if your instructions hold a role table.
4. No value.

Rules:
- Start each angle agent with the Agent tool and `subagent_type: general-purpose`. Never use `subagent_type: "fork"`.
- Pass the values as the `model` and `effort` parameters on each angle agent. Pass a parameter only if a source gave a value.
- Remove `--model` and `--effort` with their values from the arguments before you read the scope.
- Write the line `Agents: deep-reviewer on <model>, effort <effort>` in the metadata header of the report file and in the final message. Write `default` for a value that you did not pass. Use only this line format for the model and the effort of the agents.

### Scope
Review:
1. Commits on the current branch that are ahead of its upstream (fallback to main/master if no upstream)
2. All uncommitted and staged changes in the working tree

### Review Focus
Prioritize real correctness issues, bugs, security problems, broken edge cases, regressions, and clear logic errors.  
Ignore pure style nits unless they are clearly harmful.

### Default mode: report-only (when --fix is NOT present)
The findings are consumed by a **separate validation session** that verifies them and applies the fixes. Therefore, by default:
- **Do NOT apply any fixes, edits, or commits.** Do not modify any source file, no matter how trivial or certain the fix.
- Write the full report to a markdown file at the repo root named `code-review-<branch>-<YYYY-MM-DD-HHMM>.md` (sanitize `/` in branch names, e.g. `feature/foo` → `feature-foo`).
- **Do not commit, stage, or push** the report file, and do not add it to .gitignore. Leave it untracked.

### Report requirements (full detail — no summarization)
The report file must preserve every sub-agent's findings in full:
- Include **every** finding from every sub-agent, including low-priority, minor, and informational items. Do not condense, filter, or omit anything except true duplicates.
- Deduplication means collapsing identical findings only; when merging duplicates, keep the most detailed writeup.
- Each finding must retain: severity, confidence, `file:line` references, description, evidence/reasoning, and a suggested fix.
- The report holds no open decision. If the fix of a finding is a product, design, or naming choice, choose the option you recommend and write it as the suggested fix. Add a line `- **Decision:** <the choice>. Rejected: <each option not taken, with its reason in a few words>.` If no option is clearly best, or the options differ in large scope (days of work, a different design), choose the smaller, safe option and say so in the line.
- Suggested structure: metadata header (branch, commits reviewed, date, review angles/agents spawned, the `Agents:` line), a summary table of counts by severity, a `## Decisions` section (one numbered entry per `Decision` line: the finding ID, the choice in bold, and `Rejected:` with the options not taken; the smaller, safe options first), then all findings grouped by severity, each written out in full detail.

### Overview of the important findings
Each final message holds an overview, directly after the severity counts. The overview lets the user know what the review found without a read of the report file.

- Write prose, not a list of findings. Write one paragraph for a small review, and up to three paragraphs for a review with many findings.
- Cover only the findings that matter most: the highest severities, and each finding that affects safety, money, data, or user-visible behavior.
- Group related findings into themes. Name the area of the code and the kind of problem, for example "three race conditions in the sync queue". Give a finding ID only for a finding that the user must know by itself.
- State in one sentence what the remaining findings are, for example "The other 60 findings are minor: dead code, duplicated helpers, and missing edge-case checks."
- If the review found no important finding, say so in one sentence.
- In fix mode, say for each theme whether the fixes closed it or it stays open. Leave the detail of each fix to the **Fixes** item, and each open problem to the **Important** item.

The overview is for the final message only. It does not replace or shorten any finding in the report file.

### Final message (report-only mode)
Your final message must be **only** a short summary, the file path, and the decisions. It holds, in this order: the severity counts, the overview of the important findings, the `Agents:` line, the report file path, this explicit statement:

> Report saved to `<path>`. Per this skill's contract, no fixes were applied and none should be applied by this session — fixes are handled in a separate validation session.

and then a `## Decisions I made for you` section with the entries of the report's `## Decisions` section (the finding ID, the choice in bold, and one or two sentences on why; leave out the `Rejected:` text, which stays in the report file). Write "None" if the report has no decision.

Apart from the overview and the decisions, do not echo the findings into the chat. Do not suggest or begin any fixes.

### Fix behavior (only when --fix is explicitly present)
- Write the report file first (same requirements as above), then apply the fixes yourself.
- Where possible, amend the most appropriate existing commit in this branch if the fix directly relates to that code (cleaner history).
- If the fix is unrelated or warrants its own commit, create one new commit per independent fix on top of the branch.

#### Fix bar (must obey)
Fix every finding you are confident is real. Leave a finding unfixed only for one of these two reasons:

1. **Scope** — the fix needs work outside the diff: a refactor of untouched code, a new dependency, a schema or API change, or a change to a file this branch does not touch.
2. **Risk** — the fix could change behavior that you cannot verify here, because there is no test and the intended contract is unclear.

Rules that go with the bar:

- A product, design, or naming choice is **not** a reason to skip. Apply the option of the finding's `Decision` line and record it under "Decisions made".
- "Minor", "cosmetic", "low severity", "pre-existing", and "not strictly needed" are **not** reasons to skip. Fix them.
- A finding you are unsure is real is not a skip. Investigate it. Then fix it or drop it as not a finding.
- If a finding meets a skip reason but has a safe partial fix, apply the partial fix. Then report the remainder.

#### Re-triage pass (must obey)
Do this step before you write the final message. Walk your skip list one item at a time. For each item, name which of the two reasons applies. If no reason applies, fix the item now and move it to "Fixes applied". An empty skip list is a normal and good result.

### Final message (fix mode)
The report file carries the full finding detail. Before you write the final message, add a `- **Status:**` line to each finding in the report file: fixed (with the commit), or not fixed (with reason 1 or 2 and what a fix would take).

Your final message is a short summary. It holds, in this order:

1. **Findings** — the severity counts, then the overview of the important findings.
2. **Commits** — the commits after the amends, and the new commits.
3. **Fixes** — the count of fixes, with one line for each fix that matters (a bug, a safety or money point, a behavior change).
4. **Important** — anything particularly important, one line each: a safety invariant, a behavior change, a problem left open, a bug outside the diff. Write "None" if nothing applies.
5. **Still to run** — a test that the review added, a build. Write "None" if nothing applies.
6. **Report file** — the path of the report file.
7. **Agents** — the `Agents:` line.

Leave out the full finding detail, the checks that passed, and style notes. If the user asks for the full detail, point to the report file. Do not ask the user about any item. End the final message with a `## Decisions I made for you` section: one numbered entry per choice you applied (the finding ID, the choice in bold, and one or two sentences on why, with no `Rejected:` text; the smaller, safe options of large-scope choices first and marked), and each finding not fixed as a decision to leave it for later.

### Depth
Default to high thoroughness: cover each angle in full. Respect any explicit depth of review that the user asks for. This section is about the depth of the review. It does not set the `effort` parameter of the angle agents; the section "Model and effort of the review agents" sets that parameter.

Start by inspecting git status and the relevant diff, then launch the parallel review agents.
