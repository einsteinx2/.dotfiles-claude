## Standard implementation workflow

Finish each change that the user asks for with the two steps below.

1. **Commit** — invoke the `/commit` skill to split the work into logical, self-contained
   commits. Do not write the commits yourself; use the skill.
2. **Review** — invoke the `/cr` skill with `--fix`:
   - Before step 1, record `git rev-parse HEAD`. After step 1, count the new commits with
     `git rev-list --count <that-sha>..HEAD`.
   - If that count equals the number of commits that the branch is ahead of the remote default
     branch (for example `origin/main`), plain `/cr --fix` is correct.
   - If it does not, the branch carries earlier work. Scope the review explicitly:
     `/cr --fix — review only the last N commits, not the whole branch against main`.
     Without this, `/cr` reviews everything already landed on the branch again.

Then stop and report what landed. Never push and never open a PR. The user validates the change
and pushes it. After the user asks for a PR, "Auto-fix on each PR" applies.

Skip both steps only when the work touches no file under version control (pure investigation,
or edits outside a git repo).

If you are a subagent and your brief gives commit and review instructions, follow the brief.

## Auto-fix on each PR

Each time you open a PR, turn on Auto-fix for it at once. Do not ask the user first.

1. Call `mcp__ccd_pr__get_status` to read the PR that the session is bound to.
2. If the session is not bound to the new PR, bind it with `mcp__ccd_pr__bind_pr` and the PR URL.
   Then call `mcp__ccd_pr__get_status` again.
3. Call `mcp__ccd_pr__set_monitor` with `auto_fix: true` and the `url` that `get_status` reports.
4. In the report, say that Auto-fix is on.

Skip Auto-fix if the session has no `mcp__ccd_pr__*` tools (the session does not run in the
Claude desktop app), if `get_status` shows a `policy`, or if the app refuses the call. The app
accepts Auto-fix only for a PR that the user's GitHub account opened, on a repository that the
account can push to. If you skip Auto-fix, say in the report that it is off, and why.

### Pushes while Auto-fix watches a PR

The user's request to open or push a PR also approves the pushes of its Auto-fix period. Do
not ask again before each one. The approval covers only this case:

- The push goes to the head branch of that PR, and to no other branch.
- The push carries only fixes for Auto-fix events of that PR: a CI failure, a merge conflict,
  or a review comment. If the branch also holds other commits that are not on the remote, such
  as later work of this session, ask first.
- The push is a plain push, or a lease force push (`--force-with-lease --force-if-includes`)
  after a rebase or an amend of the commits of that branch. If other people or sessions also
  push to the head branch (for example a batch branch), a lease force push must carry only CI
  fixes. Else ask first.

The approval ends when the PR merges or closes, when the user turns Auto-fix off, or when the
user says to stop. Still ask before each other action outside the repository: a push to
another branch, a rebase of a shared branch onto a moved base with no CI failure, a merge, or a
new PR. A check that fails only because the base moved is not such a CI failure.
If a permission check or a hook refuses the push, stop and tell the user. Do not work around it.
After each push, tell the user what changed and why.

## Remove your worktree after its branch is merged

A worktree uses much disk space (build output, submodules), and the space stays used after the
work lands. Remove each worktree that you created as soon as its branch is merged into the
target branch (for example `main` or the feature branch), and after any push that the work needs.
Remove only the worktree. Keep the branch: it uses almost no space, and the user keeps it.

1. Check that the branch is merged: `git -C <main checkout> merge-base --is-ancestor <branch>
   <target>`. Exit code 0 means merged.
2. Check that the worktree has no work that is not committed:
   `git -C <worktree> status --porcelain --ignore-submodules=all`. Changes to generated build
   output are fine. If other changes or untracked files show, keep the worktree and tell the user.
3. Leave the worktree (use the main checkout as the directory). If you made the worktree with
   `EnterWorktree`, leave it with `ExitWorktree` and the `keep` action. Do not use the `remove`
   action: it also deletes the branch.
4. Remove the worktree:
   `git -C <main checkout> worktree remove --force <absolute worktree path>`. The `--force` is
   necessary when the worktree has a submodule or changes in a submodule. Use it only after the
   checks above.

Rules:

- Do not delete the branch (`git branch -d` or `-D`), also when it is merged. A skill that
  makes its own temporary branches (for example `/cr-apply`) still follows its own cleanup steps.
- Remove only worktrees that you created in this session. Other sessions can work in the same
  repository at the same time.
- Give each removal as one plain command with a literal absolute path. Do not use loops or shell
  variables: the safety check blocks removals that it cannot resolve.
- If the user merges the branch later (not in this session), keep the worktree. Give its path in
  the final report, so that the user can remove it.

## Open decisions: apply the recommendation, then list it

Do not stop to ask the user about an open decision or an open question. This applies to a plan,
a work item, a phase of a plan, a code review (`/cr`, `/cr-deep`), and a `/cr-apply` run, with
the reviews that its fixes trigger. Choose the recommended option, apply it, and continue. The
user follows the recommendation in most cases and changes the few they disagree with.

- The `/cr`, `/cr-deep`, and `/cr-apply` skills already apply this rule and report their
  decisions. Carry their decisions into the list below. Print a `/cr` report as the short
  summary that the skill asks for, not in full.
- If a decision has no clear recommendation, or the options differ in large scope (days of work,
  a different design), choose the smaller, safe option. Put that decision first in the list and
  mark it.
- Still ask before an action that is hard to undo or that reaches outside the repository: a
  push, a PR, a deletion of data, an issue that the user did not ask for. The one exception is
  a push of an Auto-fix fix ("Pushes while Auto-fix watches a PR").
- If the work writes a plan document, record each decision in the plan too, with the option
  that it rejects.

At the end of the task, after any `/cr` report, give a section with the heading
`## Decisions I made for you`. Format it as follows:

- Start with one or two sentences: where the decisions are recorded (if a file holds them), and
  that each decision changes only its own part of the work.
- Give one numbered list item for each decision. Start the item with a bold sentence that states
  the choice, with its identifier when the plan has one: `**C1: no long-lived streams.**`
- Follow with one to three plain sentences on what the choice does and why.
- End the item with `Rejected:` and the option or options not taken, with the reason for each
  in a few words. Omit `Rejected:` only when no real alternative existed.
- Keep the items in a fixed order: the flagged item of a large-scope decision first, then the
  order of the work.
- After the list, give a short bulleted list of the notes that you left as they are (for
  example, review notes that are not decisions), and say that the user can ask for a change.

Example item:

```markdown
3. **C4: support `private_key_jwt` now, because ChatGPT's document declares it.** Rejected:
   support `none` only and depend on ChatGPT falling back to it.
```
