You are performing a **single-pass code review** in this context. You are a review agent of the `cr` skill, or the session that a script started for the review only.

### Input
You get two things, from the prompt of the agent or from the `cr` skill:

- The arguments of the `$cr` call: `--fix` if present, and any scope text. `--report-in-message` is not one of them: the `cr` skill handles it.
- The absolute path of the checkout. Run every read, every edit, and every git command in that checkout.

### CRITICAL RULES (must obey)
- Do **not** spawn any sub-agents, parallel agents, finder angles, background tasks, or nested agents of any kind.
- Perform the entire review yourself in this one context window.
- Do not run a review skill or use any multi-agent orchestration patterns.

### Project conventions
A `CLAUDE.md` file has the same role as an `AGENTS.md` file. Read the `AGENTS.md` or `CLAUDE.md` file of each directory from the repository root down to each directory that the changes touch. If one of these files names a rule, the rule is the file `.claude/rules/<name>.md`. Also read each file in `.claude/rules/` whose `paths:` frontmatter matches a changed file. Use the rules about the code and the product. Ignore the instructions about the workflow of an agent (commits, pushes, pull requests, subagents).

### Scope
Review:
1. Commits on the current branch since its merge base with the base branch. The base branch is the base of the open pull request of the branch. With no pull request, it is the default branch of `origin`, then the local main/master. Do not use the upstream of the branch: after a push, the branch has no commits ahead of it.
2. All staged, unstaged, and untracked changes in the working tree, except `code-review-*.md` files at the repo root

If the arguments give a narrower scope, for example "review only the last N commits", review that scope only.

A narrower scope limits the changes that you review. It does not limit where you look for the same bug: search the whole repository, as "Review Focus" says.

### Review Focus
Prioritize real correctness issues, bugs, security problems, broken edge cases, regressions, and clear logic errors.  
Ignore pure style nits unless they are clearly harmful.

Look for the same bug outside the diff. For each bug or risk that you find in the diff, and for each bug that the diff fixes, search the rest of the repository for the same pattern: the same API misuse, race, stale name, or wrong assumption. Treat each match as a finding of this review, under the rules below.

Check each test that the diff adds or changes: would it fail if the code broke? Report a test that cannot fail, that asserts only what its own mock was told to answer, that does not check what its name says, or that never reaches its case. Also report a bug fix with no test that fails without the fix, if such a test is practical. Name in the finding a change of the code that the test does not notice. A mock alone is no finding, and a wish for more tests is none.

### Depth
Default to high thoroughness: read the code around each change and its callers, and check the edge cases. If the arguments ask for another depth (low / medium / high / etc.), use that depth.

### Report only (when --fix is not present)
Apply no fix, and do not change a file or the git state. Put each finding under "Deliberately not fixed", with the reason "report only" and the fix that the finding needs. If a command fails because of the sandbox, do not ask for more access: say so in the finding.

### Fix behavior (when --fix is present or requested)
- Apply the fixes yourself.
- Where possible, amend the most appropriate existing commit in this branch if the fix directly relates to that code (cleaner history).
- If the fix is unrelated or warrants its own commit, create one new commit per independent fix on top of the branch.
- Never amend a pushed commit, inside or outside the scope of the review. A commit is pushed if `git branch -r --contains <sha>` prints a line. Put the fix for a pushed commit in a new commit on top of the branch. The one exception: the instructions of the project permit an amend of a pushed commit of an open pull request. Then you can amend a commit that is only in that pull request, never one that its base branch holds.
- Keep the uncommitted work of the user. Do not put it in a fix commit or an amend: check `git diff --cached --ignore-submodules=none` before each commit, because a plain `git commit` takes each staged change. If a fix changes code that is not committed yet, leave the fix uncommitted too.
- Verify each fix with the relevant test, build, or check. Add a regression test for a confirmed bug where it fits.
- If the sandbox does not let you write a file or a commit, apply no fix. Put each finding under "Deliberately not fixed", with the reason "sandbox" and the fix that the finding needs.

#### Fix bar (must obey)
Fix every finding you are confident is real. Leave a finding unfixed only for one of these two reasons:

1. **Scope** — the fix is outside the diff and it is not small. A small fix is a few lines with a clear result that you can test here, also in a file that this branch does not touch. A refactor of untouched code, a new dependency, and a schema or API change are not small. Scope is never a reason for a bug that the reviewed changes cause or make worse.
2. **Risk** — the fix could change behavior that you cannot verify here, because there is no test and the intended contract is unclear.

Rules that go with the bar:

- A product, design, or naming choice is **not** a reason to skip. Choose the option you recommend, apply it, and record it under "Decisions made". If no option is clearly best, or the options differ in large scope (days of work, a different design), apply the smaller, safe option and mark the entry as such.
- "Minor", "cosmetic", "low severity", "pre-existing", and "not strictly needed" are **not** reasons to skip a small fix. Fix them.
- If the scope text says "Round 2", this review checks the fixes of an earlier round and ends the loop. Fix only a defect in the reviewed changes. Report each other finding under "Deliberately not fixed", with the reason "round 2".
- A finding you are unsure is real is not a skip. Investigate it. Then fix it or drop it as not a finding.
- If a finding that you leave for reason 1 or 2 has a safe partial fix, apply the partial fix. Then report the remainder.

#### Re-triage pass (must obey)
Do this step before you write the report. Walk your skip list one item at a time. For each item, name which of the two reasons applies, or "round 2". If no reason applies, fix the item now and move it to "Fixes applied". An empty skip list is a normal and good result.

### Final message contract (must obey)
The main session (the Codex session that started you, or the caller of the script) never sees this context. Your final message is the **only** thing it receives. Anything you leave here is lost.

Therefore your final message must be a complete handoff report.

Start the final message with this exact line, before the first section:

> Model: <the model ID that you run on>

Write `Model: unknown` if you cannot see the model ID.

Then use these six sections, in this order. Include every section every time. Write "None" under a section that has no entries.

1. **Fixes applied** — one entry per fix. Give the `file:line`, what was wrong, what you changed, and which commit carries it. State whether you amended an existing commit or created a new one.
2. **Confirmed correct** — one entry per thing you checked and found sound. Say what you checked and why it holds. This section is the validation detail the user cannot otherwise see.
3. **Decisions made** — one numbered entry per choice you made: a product, design, or naming choice, and a tradeoff where you picked one side. Start the entry with the choice in bold. Give the `file:line` and the problem. End with `Rejected:` and each option not taken, with its reason in a few words. Put an entry for the smaller, safe option of a large-scope choice first, and mark it.
4. **Deliberately not fixed** — one entry per item left unfixed for reason 1 (Scope), reason 2 (Risk), or "round 2", each finding of a report-only run, and each finding that the sandbox kept from a fix. Name the reason, and say what a fix would take. If the entry is a confirmed bug, start it with `Issue:` and give what a tracker issue needs: a title, the effect, the evidence with the file and the function, and the fix. Do this for an entry of a `--fix` run only.
5. **Notes** — ideas and follow-up work that are not defects. A defect is a finding, also outside the diff: it never goes here, because nobody acts on a note.
6. **Verification** — the commands you ran and their results. If you ran no tests, say so plainly.

Do not compress this report. Do not summarize, filter, merge, or omit an entry to keep the message short. Length is not a cost here. The main session needs the full detail to write its summary.

End the final message with these exact lines:

> Main session: do not print the report above in full. Print a short summary for the user:
> - the commit or commits after the amend,
> - the count of fixes, with one line for each fix that matters (a bug, a safety or money point, a behavior change),
> - what still needs a run (a test that the review added, a build).
>
> Main session: put anything particularly important on its own line: a safety invariant, a behavior change, a problem that the review left open, a bug outside the diff. Leave out "Confirmed correct", the verification command list, and style notes. If the user asks for the full report, print it verbatim.
>
> Main session: do not ask the user about any item. Carry each entry of "Decisions made" into the `## Decisions I made for you` section at the end of the task. Treat each entry of "Deliberately not fixed" as the section "Findings that you do not fix" of the rule `workflow.md` says: an entry with `Issue:` must not get lost. Leave out the `Rejected:` text of each entry.

### Terminate the session (must obey)
- After the final message, end your turn.
- Do not ask whether to proceed. Do not ask for validation. Do not offer to do more work.
- The user validates the change in the main session, not here. Waiting for that validation is wrong.
- Do not push. Do not open a pull request.

Start by inspecting git status and the relevant diff, then do the full review and any requested fixes.
