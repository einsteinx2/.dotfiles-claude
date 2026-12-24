---
name: speed-up-tests
description: Make one test suite of a repo finish sooner without losing what it checks. Measures where the time goes, fixes the largest cause first, measures again, and keeps a change only if it saves time and the tests still catch the same mistakes.
disable-model-invocation: true
argument-hint: "[suite or path] [--dry-run]"
---

Make one test suite faster. The number that counts is **how long a person waits for the result**, not the
sum of the test times. With parallel jobs, only the longest path decides: a slow test beside a slower job
costs nobody anything.

After a compaction of the conversation, read `${CLAUDE_SKILL_DIR}/SKILL.md` again.

Arguments: `$ARGUMENTS`

- A suite (for example "e2e" or "backend"), a CI workflow, or a path.
- With no suite: do step 2 for all suites from stored numbers only, show the wait for each one, recommend
  one, and ask which one.
- `--dry-run`: do steps 1 to 3, show the causes with the expected saving, and stop. Change no file of the repo.

### Rules for the whole run

- **Measure first.** Change nothing on a guess, and never report a saving that you did not measure.
- **Keep what the suite checks.** Do not delete, skip, or weaken a test, and do not take one out of a run
  that a merge waits for. If a test looks useless, name it for `/cleanup-tests`.
- **Do not buy speed with flakes:** no shorter timeout, no retry, and no shared state between tests that
  depended on a clean start.
- **One cause at a time,** in a commit of its own if the rules ask for commits. Two changes at once hide
  which one helped.
- **Do not overload the machine.** Other sessions and CI jobs can share it. More workers help only while
  cores and memory are free.
- A change of the code under test, of the CI configuration, or of the hardware is allowed only if the user
  or the project permits it. Otherwise propose it with its expected saving.
- Do not edit a file that had uncommitted changes, or that git did not track, before the run: git cannot
  restore it. `git status` hides an ignored file, so check a file before its first edit with
  `git --literal-pathspecs ls-files --error-unmatch -- <path>`. Limit the commit and its review to the
  changes of this run.
- Put scripts, logs, and reports into the scratchpad or the temporary directory, not into the repo.

### Step 1: Prepare

1. Look for a rule of the project for test speed, for example `.claude/rules/test-speed.md`, and open it
   yourself. It can name the timing tools, the limits of the machine, and the tests that must stay as they
   are. Read the rules of the project for tests and for CI too.
2. Record `git status --porcelain --untracked-files=all`, and how the suite runs: the jobs, the shards, the
   workers, and what a merge waits for.

### Step 2: Measure

1. **Use the numbers that exist first:** the durations of the last CI runs, their reports, and stored
   timing files. They cost nothing and show the real machines. Use successful runs of the same kind. They
   show where to look, but an old run is no "before" for step 4: the code can have changed since.
2. **Find the longest path:** the chain of jobs that the end waits for. Take it from the dependencies of the
   jobs and their start and end times, in several runs. The longest job can be outside it.
3. **Split the wait on that path into its parts:** the queue, the setup (checkout, install, build), the start
   of the servers, the tests, and the end. Name the file or the test that takes the most time.
   Calculate the best possible result: if this part took no time, what would the wait be?
4. **Compare the machines.** If the last job is always on the same host, the host or its tests can be the
   cause. Compare the same tests on another host before you decide. With no other host, use a profile.
5. **Get the noise.** Take at least three runs of the same thing. A saving smaller than their spread is no
   saving.
6. In this step, run something yourself only for a detail that the stored numbers do not have, and only the
   smallest part that shows it.

### Step 3: Find the cause

Look inside the longest part, with a profile or with timestamps, before you name a cause:

| Cause | How it shows | Usual fix |
|-------|--------------|-----------|
| A real sleep or a polling loop | The time does not change with the CPU load | A fake clock, or a wait for the signal |
| The same setup for each test | Each test starts with the same slow steps | Do it one time, if no test changes it |
| Setup through the UI | A test clicks through screens that it does not check | Set the state through the API |
| The same case at a slow level many times | A browser test for each value of a table | Make each case cheaper, and keep all of them. Fewer cases are a proposal for `/cleanup-tests` |
| A wait that ends only on a timeout | One step takes exactly the limit | Wait for the event that ends it |
| No parallel run | One core is busy | Parallel tests, after a check for shared state |
| Bad distribution | One shard ends long after the others | New timing data, or a split of the longest file |
| Setup is longer than the tests | Short tests in a long job | A cache, or fewer jobs with more tests each |
| Too many workers | Each test is slower than alone | Fewer workers |
| Unequal machines | The same work takes longer on one host, and that host ends last | Less work for the slow host, fewer jobs at once on it, or a shared queue |
| The app is slow | The time is in the code under test | A finding for the user, not a change of the test |

**A shared queue:** each job takes the next small batch of tests when it is free, so a fast or idle machine
does more. At the end of each run, a check must fail the run unless each test ran exactly once, also when a
machine drops out.

Order the causes by the time that they save **on the longest path**, then by risk. With `--dry-run`, show
this list now and stop.

### Step 4: Fix, one cause at a time

For each cause, from the top:

1. Run the current code before the change, at least three times. Record which tests run, their results, and
   the time.
2. Make the smallest change that removes the cause.
3. Measure again the same way: the same machines, the same state of the caches, and the same number of runs.
   Only your change may differ. Compare the middle value.
4. **Check that nothing was lost:**
   - The same tests run, with the same results. If a test is missing, undo the change.
   - If you changed what a test or its setup does, and not only when it runs, break the code on purpose for
     each claim of that test. Run the old and the new test: both must pass without the break, and fail because
     of it. A test that was skipped, not built, or cut off, or that failed for another reason, has no result
     and proves nothing. Never break the working tree: use a copy or an overlay.
   - Repeat each changed test, also under load and in another order. If you changed the setup, the workers,
     the shards, or the order, repeat all tests that run in the new way. One flake undoes the change.
5. **Keep the change only if the saving is larger than the noise** and the check found no loss. Otherwise undo
   it, and note what you learned.
6. Look for the longest path again: it can be another one now.

Stop when the next cause saves less than the noise, or needs a permission that you do not have.

### Step 5: Report

- The wait before and after, with the number of runs, and where you measured it. Say if a number is a
  calculation and not a measurement.
- Each change that stayed: the cause, the saving, and how you checked that the tests still find the same
  mistakes.
- Each change that you undid, and why.
- What the end waits for now, and the next cause with its expected saving.
- Findings outside the tests: slow app code, CI settings, hardware.
- If the project has no rule for test speed, offer to write one with the tools and limits that you found.
