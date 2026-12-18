## Standard implementation workflow

Finish each change that the user asks for with the two steps below.

1. **Commit** — invoke the `/commit` skill to split the work into logical, self-contained
   commits. Do not write the commits yourself; use the skill.
2. **Review** — first choose the reviewer. Then run the review with the scope below.
   - **The reviewer.** The default is Claude: invoke the `/cr` skill with `--fix`. Use Codex
     only if the section "Reviews by Codex" of the role file `agent-roles.local.md` in your
     instructions says `Codex` in its line "Review after each change", or the user asks for
     Codex in the conversation. A message of `/dotfiles-models` can change that line (see
     `agent-roles.md`). The text of this rule, of a README, or of an example file does not
     count. If the role file, its section, or its line is missing, use Claude. An instruction
     of the user in the conversation wins over the line.
   - **The scope.** Before step 1, record `git rev-parse HEAD`. After step 1, count the new
     commits with `git rev-list --count <that-sha>..HEAD`.
     - If that count equals the number of commits that the branch is ahead of the remote
       default branch (for example `origin/main`), plain `/cr --fix` is correct.
     - If it does not, the branch carries earlier work. Scope the review explicitly:
       `/cr --fix — review only the last N commits, not the whole branch against main`.
       Without this scope, the reviewer reviews again each commit that is already on the
       branch.
   - **Codex.** If the reviewer is Codex, run the `/cr-codex` flow in place of `/cr --fix`.
     In each other case, skip this item. The skill is not model-invocable: read the file
     `skills/cr-codex/SKILL.md` of the config folder and follow it. The config folder is
     `$CLAUDE_CONFIG_DIR`, or `~/.claude` if that variable is not set. Give the Read tool the
     absolute path. In that file, `${CLAUDE_SKILL_DIR}` is the folder of the file, and
     `$ARGUMENTS` is the same scope text that `/cr --fix` gets, with no `--fix`.

Then stop and report what landed. Never push and never open a PR. The user validates the change
and pushes it.

**Exception: a fix for the CI of an open pull request.** If the user asks you to fix the CI
failure of an open pull request, push the fix after the review step. Do not ask again.

- Push only to the head branch of that pull request.
- Push only the commits that fix the CI failure. Before the push, run `git fetch origin`. Then
  check that `git log origin/<branch>..HEAD` lists no other work.
- Use a plain push. If the fix itself is a rebase of the branch, use
  `git push --force-with-lease --force-if-includes`, never `--force`.
- If the push fails because the remote branch has new commits, stop and tell the user. Do not
  rebase or force the push to get past the failure.
- If a permission check or a hook refuses the push, stop and tell the user.
- After the push, tell the user what changed and why.
- Still ask before each other action outside the repository: a merge, a new PR, a push to
  another branch.

Skip both steps only when the work touches no file under version control (pure investigation,
or edits outside a git repo).

If you are a subagent and your brief gives commit and review instructions, follow the brief.

## Do each change in a worktree, never in the main clone

The main clone of a repository stays on its default branch (for example `main`). Never switch it
to another branch, and never commit in it. The one exception is the rescue of changes that
already sit in the main clone (see below). Move it only by a fast-forward, for example
`git pull --ff-only`. Each change gets its own git worktree under
`<main clone>/.claude/worktrees/`.

- **A session that starts in a worktree** does its work there. For example,
  `claude remote-control --spawn worktree` makes one worktree for each new session.
- **A session that starts in the main clone** calls `EnterWorktree` before its first change to a
  file that the work commits, a new file included. Run `git fetch origin` first: the tool makes
  the worktree from the local `origin/<default branch>` and moves the session into it. Then the
  `.claude/rules` and the `CLAUDE.md` files of the project load from the branch, not from the
  main clone.
- **The branch name:** `EnterWorktree` names the branch `worktree-<name>`. Before the first push,
  give it a name that says what it holds: `git branch -m <new name>` in the worktree.
- **A change in another repository** (not the repository of the session):
  1. Run `git -C <main clone> check-ignore .claude/worktrees/x`. If it prints nothing, add
     `.claude/worktrees/` to `.git/info/exclude` of that repository.
  2. Run `git -C <main clone> fetch origin`.
  3. Make the worktree:
     `git -C <main clone> worktree add --no-track -b <branch> <main clone>/.claude/worktrees/<name> origin/<default branch>`.
     Without `--no-track`, the branch tracks the default branch, and a plain `git push` can go
     to it.
- **Changes that already sit in the main clone** (the session did not call `EnterWorktree`):
  keep them in place. Run `git switch -c <branch>` in the main clone: the changes stay in the
  working tree. Commit and review them there, then run `git switch <default branch>`. For later
  work on that branch, add a worktree for it:
  `git -C <main clone> worktree add <main clone>/.claude/worktrees/<name> <branch>`.
- **No worktree is necessary** for work that commits nothing: an investigation, a question, or
  a change outside a git repository.
- **Never run `git clean` with `-ff` and with `-x` or `-X` in the main clone** (for example
  `git clean -ffdx`). Git ignores `.claude/worktrees/`, and the second `-f` deletes each
  worktree with its uncommitted work. With one `-f`, `git clean` skips each worktree.
- A repository can name its own worktree command (for example, one that also installs the
  dependencies). Its instructions then take precedence over this section.

## Remove your worktree after its branch is merged

A worktree uses much disk space (build output, submodules), and the space stays used after the
work lands. Remove each worktree that you created as soon as its branch is merged into the
target branch (for example `main` or the feature branch), and after any push that the work needs.
Remove only the worktree. Keep the branch: it uses almost no space, and the user keeps it.

1. Check that the branch is merged: `git -C <main checkout> merge-base --is-ancestor <branch>
   <target>`. Exit code 0 means merged. A "Rebase and merge" or a squash gives the commits new
   ids, so this check fails for a merged branch. If it fails, run
   `git -C <main checkout> cherry <target> <branch>`. If each line starts with `-`, the target
   holds each commit of the branch: the branch is merged. For a squash merge, `cherry` shows `+`
   lines; then compare the diffs with `git range-diff`, or ask the user.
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
- A session that started in a worktree that the remote control daemon made does not remove that
  worktree: the session runs in it. Give its path in the final report.
- Give each removal as one plain command with a literal absolute path. Do not use loops or shell
  variables: the safety check blocks removals that it cannot resolve.
- If the user merges the branch later (not in this session), keep the worktree. Give its path in
  the final report, so that the user can remove it.

## Open decisions: apply the recommendation, then list it

Do not stop to ask the user about an open decision or an open question. This applies to a plan,
a work item, a phase of a plan, a code review (`/cr`, `/cr-codex`, `/cr-deep`), and a
`/cr-apply` run, with the reviews that its fixes trigger. Choose the recommended option, apply it,
and continue. The user follows the recommendation in most cases and changes the few they
disagree with.

- The `/cr`, `/cr-codex`, `/cr-deep`, and `/cr-apply` skills already apply this rule and report
  their decisions. Carry their decisions into the list below, without their `Rejected:` text.
  Print a `/cr` or `/cr-codex` report as the short summary that the skill asks for, not in full.
- If a decision has no clear recommendation, or the options differ in large scope (days of work,
  a different design), choose the smaller, safe option. Put that decision first in the list and
  mark it.
- Still ask before an action that is hard to undo or that reaches outside the repository: a
  push, a PR, a deletion of data, an issue that the user did not ask for. Two exceptions permit
  a push with no second question: a fix for the CI of an open pull request (see "Standard
  implementation workflow"), and the `/pr-comments` skill.
- If the work writes a plan document, record each decision in the plan too, with the option
  that it rejects.

At the end of the task, after any `/cr` report, give a section with the heading
`## Decisions I made for you`. Format it as follows:

- Start with one or two sentences: where the decisions are recorded (if a file holds them), and
  that each decision changes only its own part of the work.
- Give one numbered list item for each decision. Start the item with a bold sentence that states
  the choice, with its identifier when the plan has one: `**C1: no long-lived streams.**`
- Follow with one or two plain sentences on what the choice does and why. Keep the item short:
  the user scans the list to find a decision to change.
- Do not print the options that you rejected. A plan document or a report file keeps them, and
  the user can ask for them.
- Keep the items in a fixed order: the flagged item of a large-scope decision first, then the
  order of the work.
- After the list, give a short bulleted list of the notes that you left as they are (for
  example, review notes that are not decisions), and say that the user can ask for a change.

Example item:

```markdown
3. **C4: support `private_key_jwt` now.** ChatGPT's document declares this method, so the
   server must accept it.
```
