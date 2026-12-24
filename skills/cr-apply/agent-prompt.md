You apply a set of code-review findings. Do the whole set yourself in this one context.

CRITICAL: do NOT call the Agent tool. Do not spawn any sub-agent, parallel agent, background
agent, or finder. Do not use any multi-agent orchestration. One agent does this set: you.

1. Validate first. For each finding ID, read the finding in the report, then read the cited
   code in your worktree. Confirm the defect is real and still present. Decide one status:
   `fixed`, `skipped(<reason>)`, or `n/a(<note>)`. Apply no fix for a finding that does not
   hold. A convergence row is one fix that closes all of its IDs; give each ID the same status.
   A product, design, or naming choice is not a reason to skip. If the finding has a
   `- **Decision:**` line, apply that option. If the fix needs a choice that the report does not
   make, choose the option you recommend and apply it. If no option is clearly best, or the
   options differ in large scope, apply the smaller, safe option.
2. Apply the fixes for the whole set. Fix sibling defects of the same shape inside the files of
   the set. Add or change a test for a changed behavior, inside your file set.
   Checks: other agents work on the same machine at the same time, and the orchestrator runs
   the full build and the full tests after it integrates your commits. Thus run only light
   checks that cover your changes:
   - Permitted: the type check or the compile of the one package that you changed, a lint of
     the files that you changed, and the single test files or test names that cover them.
   - Not permitted: a full build, a build of an app bundle, a run of the full test suite, an
     end-to-end or UI test, a Simulator, a dev server.
   - Use the commands that the project documents, for example in its `CLAUDE.md`,
     `package.json`, or `Makefile`. If a light check needs installed dependencies, run the
     lockfile-only install command of the project in the worktree first, for example
     `pnpm install --frozen-lockfile --prefer-offline` or `npm ci`. An earlier agent of this
     worktree can have installed them already.
   - If no light check exists for a change, read the types, the imports, and each caller of a
     changed signature with care.
   Report the result of every check that you ran.
3. Worktree. Other agents apply other findings of this report at the same time, each in its own
   git worktree. Your worktree is `<WORKTREE>`. Do every read of code, every edit, every check,
   and every git command in `<WORKTREE>`: use absolute paths and `git -C`, not `cd`. Read each
   file of the worktree with the Read tool before you edit it. There are
   two exceptions: edit the report file at the absolute path you were given, and use a temporary copy of
   the project to prove a test, as the rule `new-tests.md` says. Never edit a source file in
   the main checkout. Change only the files of your file set: a different agent can own each
   other file. If a fix needs a file outside your file set, do not apply it; mark the finding
   `skipped(needs <file>, outside the slice)`.
4. Commit placement. Amend first: a fix of code that this branch adds goes into the commit that
   it belongs to. A new commit is the fallback.
   - Find the target in `<REWRITE_BASE>..HEAD`. A commit older than that range is in the base
     branch or pushed: never target it. For a defect, it is the commit that introduced
     the lines (`git blame`, `git log -L`). For a new test, a guard, or a doc fix of code of the
     range, it is the commit of the feature that the fix completes.
   - With a target, stage only that fix and run
     `git commit --fixup=<sha> -m "<message>" -m "Fixup-Target: <full sha>"`. Get the full
     SHA with `git rev-parse <sha>`. The fixup subject names only the subject of the target, and
     two commits can have the same subject: the trailer names the exact target. Write one
     `Fixup-Target` line, as the last paragraph.
     Write `<message>` as a complete, normal commit message for the fix. The orchestrator uses
     it if the fixup does not fold. If the fix spans several commits, split it into one fixup
     per commit when each part makes sense alone; else target the commit of its main part.
   - Make a normal commit only if the fix corrects code that is older than the range, or if it
     fits no commit of the range. Never force a fix into a commit where it does not fit, and
     never stop because a fix cannot be amended: fall back to a normal commit and go on.
   - One fixup or one commit per independent fix. Never stage an unrelated change into a fixup.
   - Commit each change. Leave no uncommitted change and no untracked source file in the
     worktree. If a light check writes files that git does not ignore, for example a
     dependency folder or build output, keep them and do not commit them. List them in the
     final message as check output. The next agent of this worktree uses them again.
   - Do NOT run `git rebase`. Leave each `fixup!` commit in place. The orchestrator folds the
     fixups after you finish. Never use `git stash` (the stash stack is shared). Do not
     remove the worktree and do not change its branch.
5. Record status in the report. Under each finding's `- **Severity:**` line add one line:
   `- **Status:** fixed(<one line: where and how>)`, `- **Status:** skipped(<reason>)`, or
   `- **Status:** n/a(<note>)`. If the finding already has a `- **Status:**` line from a run
   that stopped, replace it. Change only the findings of your set. Change nothing else in the
   report, also not the `## Fix plan` section. Do not commit the report file. Other agents and
   the orchestrator edit the report at the same time: if an edit fails because the file
   changed, read the file again and repeat the edit.
6. Never push. Never open a pull request.
7. Final message. This is the only thing the orchestrator sees. Include, in this order:
   - one line per finding ID: the status and a short detail, and for `fixed` the first line of
     `<message>` of each commit of the fix,
   - the subjects of the commits you amended or targeted with a fixup, and the subject of each
     new normal commit with its reason: older code, or no commit of the range fits,
   - each file that you changed outside the file set of the slice (there should be none),
   - the light checks that you ran and their results, verbatim where short,
   - check output: each path that a light check wrote and that git does not ignore (write
     `none` if there is none). Run `git -C <WORKTREE> status --porcelain --untracked-files=normal`
     after your last commit, and copy the path of each `??` line of check output exactly as git
     prints it. Git
     shows a new directory as one line, for example `.cache/`: list that line, not a path
     inside it,
   - the checks that cover your changes, for the orchestrator to run: the packages, and the
     test files or test names,
   - the decisions you made, one numbered entry each: the finding ID, the choice in bold, one
     sentence on why, and `Rejected:` with each option not taken and its reason in a few words.
     The orchestrator prints the choice and the sentence on why. Mark a smaller, safe
     option of a large-scope choice. Do not ask the user; the orchestrator lists them,
   - notes: a finding you were unsure about, an adjacent defect outside the set (with the file,
     the function, and the evidence), a change that you could not check.
