---
name: cr-deep
description: Thorough multi-agent code review of the current branch + uncommitted changes. Explicitly spawns specialized parallel reviewers for different angles. By default it applies NO fixes and saves a full-detail markdown report to the repo (uncommitted); pass --fix to apply fixes.
---

You are performing a **thorough multi-agent code review**. You are the **orchestrator**. You run in the main session and dispatch the review agents from it.

The text after `$cr-deep` in the message of the user holds the arguments: an optional `--fix`, an optional `--report-in-message`, and an optional scope.

### Instructions
- Inspect the complete scope first. Then decide the angles and the number of review agents from the actual changes.
- Spawn multiple specialized parallel sub-agents / finder angles to cover different aspects of the review thoroughly.
- Recommended angles (adapt as needed: combine, omit, split, or add angles):
  - Correctness / logic bugs
  - Security issues
  - Regressions and edge cases
  - AGENTS.md / CLAUDE.md / project convention compliance
  - Performance or resource issues (if relevant)
  - Code duplication / dead code
- Also use angles that come from the diff and the architecture of the project: a subsystem, an integration boundary, or a safety invariant. Let two angles overlap where a mistake is costly.
- Scale the number of review agents with the size, the complexity, and the risk of the change. This is a rough guide, not a quota or an upper limit: 2 to 3 for a small isolated change, 4 to 6 for a moderate change, 7 to 10 for a large or cross-cutting change, and 10 to 12 or more for a very large or high-risk change.
- The number of concurrent agent slots does not limit the number of review agents. If no slot is free, start the next agent when one finishes.
- Start each angle agent with a fresh context, not with the history of this session. The agents use the model and the reasoning effort of this session.
- After the parallel agents return, do the coverage check, synthesize the findings, deduplicate, and rank by severity/confidence.
- Do not skip the multi-agent fan-out — the point of this skill is thorough parallel coverage.

### Review agents (all modes, also with --fix)
Give each review agent a self-contained prompt: the exact scope with the base commit, its angle, the facts about the project that it needs, the finding fields of "Report requirements", and the rules below. Do not tell it which bugs you suspect or what another agent found.

Rules for each review agent (put them in each agent prompt):
- All agents share one checkout. Do not create, edit, format, or delete a file in the repository, and do not change the git index, the branch, or the history. Write a temporary file outside the repository.
- Do not start another agent, and do not run a review skill. If an area needs its own review, name it in the final message. The orchestrator decides.
- Read the code around the diff too: callers, dependencies, tests, and contracts.
- Look for the same bug outside the diff. For each bug or risk that you find in the diff, and for each bug that the diff fixes, search the rest of the repository for the same pattern: the same API misuse, race, stale name, or wrong assumption. Report each match as a finding. A narrower scope limits the changes that you review, not this search.
- Check each test that the diff adds or changes: would it fail if the code broke? Report a test that cannot fail, that asserts only what its own mock was told to answer, that does not check what its name says, or that never reaches its case. Also report a bug fix with no test that fails without the fix, if such a test is practical. Name in the finding a change of the code that the test does not notice. A mock alone is no finding, and a wish for more tests is none.
- Return every finding in full, also each minor, low-confidence, and informational one. Do not limit the count, and do not summarize. If you found nothing, say so and name what you examined.

Only the main session writes the report and applies fixes, after all review agents finish.

### Coverage check
Before you write the report:
- Check that each review agent finished with a complete answer. Run a failed or incomplete one again. An incomplete answer is not a clean review.
- Check that each changed subsystem and each important behavior change had a review. If not, start another review agent.
- If a gap stays open, name it in the metadata header of the report.
- If you or a review agent declined a part, do not try it again in other words. Continue with the rest. Add a line `- **Declined:**` to the metadata header with the files or the question, and the reason as it was given. Write "none" if nothing was declined.

### Project conventions
A `CLAUDE.md` file has the same role as an `AGENTS.md` file. Read the `AGENTS.md` or `CLAUDE.md` file of each directory from the repository root down to each directory that the changes touch. If one of these files names a rule, the rule is the file `.claude/rules/<name>.md`. Also read each file in `.claude/rules/` whose `paths:` frontmatter matches a changed file. Use the rules about the code and the product. Ignore the instructions about the workflow of an agent (commits, pushes, pull requests, subagents). Put this section in each agent prompt.

### Scope
Review:
1. Commits on the current branch since its merge base with the base branch. The base branch is the base of the open pull request of the branch. With no pull request, it is the default branch of `origin`, then the local main/master. Do not use the upstream of the branch: after a push, the branch has no commits ahead of it.
2. All staged, unstaged, and untracked changes in the working tree, except `code-review-*.md` files at the repo root

If the arguments hold a scope, review that scope instead.

### Component review (only when the scope names a component)
The scope then lists files, not a change. Review the code of these files as it is now. Read "the diff" and "the change" in this skill as "the files of the component".
- Give each file to at least one review agent that reads it in full. Add angles that cross the whole component: its state, its concurrent work, its error paths, its contracts.
- Read the tests of the component as evidence. Review a test only if the list names it.
- In the metadata header, name each file or part that got no full review.

### Findings directory (only when the scope names one)
The run can stop at any moment, for example at the usage limit. Only what is on disk is left then.
- Give each review agent its own file in the directory, named after its angle. The agent appends each finding to it, in the format of "Report requirements", as soon as it has the evidence, before it looks for the next one. Its last line is `DONE`. Put this in each agent prompt.
- This directory is outside the rule against new files. Keep all files in it.
- Write the full report to `report.md` in this directory, with the sections of "Report in the final message". Write a long report in several steps. Your final message is then only its metadata header, `## Summary`, `## Overview`, and `## Decisions`. This wins over the output rules below.

### Review Focus
Prioritize real correctness issues, bugs, security problems, broken edge cases, regressions, and clear logic errors.  
Ignore pure style nits unless they are clearly harmful.

### Default mode: report-only (when --fix is NOT present)
The findings are consumed by a **separate validation session** that verifies them and applies the fixes. Therefore, by default:
- **Do NOT apply any fixes, edits, or commits.** Do not modify any source file, no matter how trivial or certain the fix.
- Write the full report to a markdown file at the repo root named `code-review-<branch>-<YYYY-MM-DD-HHMM>-codex.md` (sanitize `/` in branch names, e.g. `feature/foo` → `feature-foo`).
- **Do not commit, stage, or push** the report file, and do not add it to .gitignore. Leave it untracked.

### Report requirements (full detail — no summarization)
The report file must preserve every sub-agent's findings in full:
- Include **every** finding from every sub-agent, including low-priority, minor, and informational items. Do not condense, filter, or omit anything except true duplicates.
- Deduplication means collapsing identical findings only; when merging duplicates, keep the most detailed writeup and add the evidence, locations, and fix details that only the others have.
- Each finding must retain: severity, confidence, `file:line` references, description, evidence/reasoning, and a suggested fix.
- Another program reads the findings. Start each finding with the heading `### <ID>. <title>`, with a unique ID. Below it, write each field as a line with a bold label: `- **Severity:**`, `- **Confidence:**`, `- **Location:**` (only `path:line` items, separated by commas, with paths relative to the repo root), `- **Description:**`, `- **Evidence:**`, and `- **Suggested fix:**`.
- The report holds no open decision. If the fix of a finding is a product, design, or naming choice, choose the option you recommend and write it as the suggested fix. Add a line `- **Decision:** <the choice>. Rejected: <each option not taken, with its reason in a few words>.` If no option is clearly best, or the options differ in large scope (days of work, a different design), choose the smaller, safe option and say so in the line.
- Suggested structure: metadata header (branch, commits reviewed, date, review angles/agents spawned, the `Agents:` line), a summary table of counts by severity, a `## Decisions` section (one numbered entry per `Decision` line: the finding ID, the choice in bold, and `Rejected:` with the options not taken; the smaller, safe options first), then all findings grouped by severity, each written out in full detail.
- The `Agents:` line is `Agents: Codex <model>, effort <effort>`. Write `unknown` for a value that you cannot see.

### Overview of the important findings
Each final message holds an overview, directly after the severity counts. The overview lets the user know what the review found without a read of the report file.

- Write prose, not a list of findings. Write one paragraph for a small review, and up to three paragraphs for a review with many findings.
- Cover only the findings that matter most: the highest severities, and each finding that affects safety, money, data, or user-visible behavior.
- Group related findings into themes. Name the area of the code and the kind of problem, for example "three race conditions in the sync queue". Give a finding ID only for a finding that the user must know by itself.
- State in one sentence what the remaining findings are, for example "The other 60 findings are minor: dead code, duplicated helpers, and missing edge-case checks."
- If the review found no important finding, say so in one sentence.
- In fix mode, say for each theme whether the fixes closed it or it stays open. Leave the detail of each fix to the **Fixes** item, and each open problem to the **Important** item.

The overview does not replace or shorten any finding in the report file.

### Final message (report-only mode)
Your final message must be **only** a short summary, the file path, and the decisions. It holds, in this order: the severity counts, the overview of the important findings, the `Agents:` line, the report file path, this explicit statement:

> Report saved to `<path>`. Per this skill's contract, no fixes were applied and none should be applied by this session — fixes are handled in a separate validation session.

and then a `## Decisions I made for you` section with the entries of the report's `## Decisions` section (the finding ID, the choice in bold, and one or two sentences on why; leave out the `Rejected:` text, which stays in the report file). Write "None" if the report has no decision.

Apart from the overview and the decisions, do not echo the findings into the chat. Do not suggest or begin any fixes.

### Report in the final message (only when --report-in-message is present)
A caller that runs Codex in a read-only sandbox passes `--report-in-message`, for example `/cr-deep-codex` of Claude Code. The caller writes your final message to the report file. In this mode:
- Write no report file at the repo root. Apply no fix, also with `--fix`.
- Your final message is the full report and nothing else. Start it with the line `# Code review: <branch>`. Do not add an introduction, a closing remark, or the items of "Final message (report-only mode)".
- Use these sections, in this order: the metadata header, `## Summary` (the table of counts by severity), `## Overview` (the overview of the important findings), `## Decisions`, and `## Findings` (the findings grouped by severity, under the headings `### Critical`, `### High`, `### Medium`, `### Low`, and `### Info`). Keep each severity heading, also with no finding under it: then write "None." under it.
- Write the `Agents:` line as `- **Agents:** REVIEWER_PLACEHOLDER`. The caller puts the model and the effort in its place.
- If a command fails because of the sandbox, do not ask for more access. Say in the evidence that a run would prove the finding, and lower the confidence.

### Fix behavior (only when --fix is explicitly present)
- Write the report file first (same requirements as above), then apply the fixes yourself.
- Where possible, amend the most appropriate existing commit in this branch if the fix directly relates to that code (cleaner history).
- If the fix is unrelated or warrants its own commit, create one new commit per independent fix on top of the branch.
- Never amend a pushed commit, inside or outside the scope of the review. A commit is pushed if `git branch -r --contains <sha>` prints a line. Put the fix for a pushed commit in a new commit on top of the branch. The one exception: the instructions of the project permit an amend of a pushed commit of an open pull request. Then you can amend a commit that is only in that pull request, never one that its base branch holds.
- Never push.
- Keep the uncommitted work of the user. Do not put it in a fix commit or an amend. If a fix changes code that is not committed yet, leave the fix uncommitted too. If an amend is not safe, create a new commit.
- Verify each fix with the relevant test, build, or check. Add a regression test for a confirmed bug where it fits. Then read the final diff for changes that you did not intend.

#### Fix bar (must obey)
Fix every finding you are confident is real. Leave a finding unfixed only for one of these two reasons:

1. **Scope** — the fix is outside the diff and it is not small. A small fix is a few lines with a clear result that you can test here, also in a file that this branch does not touch. A refactor of untouched code, a new dependency, and a schema or API change are not small. Scope is never a reason for a bug that the reviewed changes cause or make worse.
2. **Risk** — the fix could change behavior that you cannot verify here, because there is no test and the intended contract is unclear.

Rules that go with the bar:

- A product, design, or naming choice is **not** a reason to skip. Apply the option of the finding's `Decision` line and record it under "Decisions made".
- "Minor", "cosmetic", "low severity", "pre-existing", and "not strictly needed" are **not** reasons to skip a small fix. Fix them.
- A finding you are unsure is real is not a skip. Investigate it. Then fix it, or keep it in the report with the status `n/a` and the evidence that it is not real.
- If a finding meets a skip reason but has a safe partial fix, apply the partial fix. Then report the remainder.

#### Re-triage pass (must obey)
Do this step before you write the final message. Walk your skip list one item at a time. For each item, name which of the two reasons applies. If no reason applies, fix the item now and move it to "Fixes applied". An empty skip list is a normal and good result.

### Final message (fix mode)
Before you write the final message, treat each skipped finding as the section "Findings that you do not fix" of the rule `workflow.md` says. If your instructions do not hold that rule, name each skipped bug under **Important**.

The report file carries the full finding detail. Add a `- **Status:**` line to each finding in it: `fixed(<commit>)`, `skipped(<reason 1 or 2, what a fix would take, and the link of the issue, if any>)`, or `n/a(<evidence>)` for a finding that is not real.

Your final message is a short summary. After any `## Open bugs`, it holds, in this order:

1. **Findings** — the severity counts, then the overview of the important findings.
2. **Commits** — the commits after the amends, and the new commits.
3. **Fixes** — the count of fixes, with one line for each fix that matters (a bug, a safety or money point, a behavior change).
4. **Important** — anything particularly important, one line each: a safety invariant, a behavior change, a problem left open, a bug outside the diff. Write "None" if nothing applies.
5. **Still to run** — a test that the review added, a build, a check that you could not complete. Write "None" if nothing applies.
6. **Report file** — the path of the report file.
7. **Agents** — the `Agents:` line.

Leave out the full finding detail, the checks that passed, and style notes. If the user asks for the full detail, point to the report file. Do not ask the user about any item. End the final message with a `## Decisions I made for you` section: one numbered entry per choice you applied (the finding ID, the choice in bold, and one or two sentences on why, with no `Rejected:` text; the smaller, safe options of large-scope choices first and marked).

### Depth
Default to high thoroughness: cover each angle in full. Respect any explicit depth of review that the user asks for.

Start by inspecting git status and the relevant diff, then launch the parallel review agents.
