---
name: cleanup-tests
description: Review and clean up the existing tests of one area of a repo. Finds tests that cannot fail, tests that only check their own mocks, wrong or missing assertions, and tests that repeat another test. Proves each finding by breaking the code under test on purpose, then fixes, merges, or deletes the test, and asks before it removes a test of something critical.
disable-model-invocation: true
argument-hint: "[path ...] [--dry-run]"
---

Clean up the tests of one area. The question for each test is: **would it fail if the code broke?**

A test earns its place if a realistic mistake in the code of the project makes it fail, and no other test
reports that mistake as clearly. The number of tests and the coverage percentage are not goals.

After a compaction of the conversation, read `${CLAUDE_SKILL_DIR}/SKILL.md` again.

Arguments: `$ARGUMENTS`

- One or more paths: a package, a folder, or a test file.
- With no path: list the areas with their number of tests and lines, recommend one, and ask which one.
- `--dry-run`: do steps 1 to 4 up to the proposal, show it, and stop. Change no file of the repo.

### Rules for the whole run

- **Read the code before you judge its test.** A name, a length, or a mock proves nothing.
- **Never delete a test on suspicion.** Step 3 gives the proof, or the test stays.
- **Never weaken an assertion** to make a test pass. If a corrected test fails on the unchanged code, the
  code has a bug or the expectation is wrong: find out which one, and report it.
- **A mock is no defect.** The defect is an assertion that only repeats what the mock was told to answer.
- Change only tests and test helpers. A change of the code under test is a proposal for the user.
- This is no work on speed: that is `/speed-up-tests`. Only replace a real sleep or a polling loop in a test
  that you rewrite anyway, with a fake clock or a signal.
- **Leave work that is not yours alone.** Do not edit a file that had uncommitted changes, or that git did
  not track, before the run: git cannot restore it. `git status` hides an ignored file, so check a file before
  its first edit with `git --literal-pathspecs ls-files --error-unmatch -- <path>`. Put what you found there
  into the report.
- Put scripts, copies, and coverage files into the scratchpad or the temporary directory, not into the repo.
- Commit only if the rules of the user or of the project ask for it. Limit the commit and its review to the
  changes of this run, also if a skill such as `/commit` takes all changes by default.

### Critical tests

Ask the user before you delete, merge, or weaken a test that protects something critical:

- money, login and permissions, security, privacy, or the loss of data;
- each thing that the instructions of the project call a safety rule or an invariant.

In doubt, a test is critical. A new or a stricter assertion in a critical test needs no question.

### Step 1: Prepare

1. Look for a rule of the project for test cleanup, for example `.claude/rules/test-cleanup.md`, and open
   it yourself: a rule with a `paths:` list may not be loaded. It can add critical areas, accepted
   patterns, and commands. It cannot remove an entry of "Critical tests". Read the rules of the project
   for tests too. Give all of this to each agent that you start.
2. Limit the scope to what you can read in full, code and tests together: about 5,000 lines in one run.
   For more, name the parts and start with one.
3. Record the baseline: `git status --porcelain --untracked-files=all` of the whole repo, one run of the
   tests of the area with the result of each test (passed, failed, skipped), and the coverage by function.
   If a test fails before your work, find out why first.

### Step 2: Read and list the suspects

Read each test, its helpers, and the code under test. Look for:

- **It cannot fail:** no assertion, one that is always true, an ignored error, an assertion in a callback
  that may never run, or a loop over a list that can be empty.
- **It never reaches its case:** the setup gives the error to the wrong user, or an earlier step already
  returns, so the test passes with nothing tested.
- **It checks the mock:** the asserted value comes from the mock and passes through no logic.
- **It does not check its claim.** Compare each claim of the name and the comments with an assertion.
- **It stops too early:** it waits for the first event, and then says that no second one came.
- **It repeats:** another test, perhaps of the package below, fails for each mistake that this one finds.
- **It tests the language or a library,** a constant, or a plain getter.
- **It copies the logic** of the code to compute the expected value.
- **It never runs:** a skip with no reason, or a build tag that no job uses.
- **Dead helpers:** a field, a fake, or a fixture that nothing reads.

### Step 3: Prove it

Break the code on purpose, one break at a time, and record the result of each test. Write the breaks as a list
(name, file, old text, new text) and let a script run them, because step 5 runs the same list again.

- **Never break the working tree.** Use an overlay of the build tool (`go test -overlay`) or a copy.
- Cover each claim of a test, and each branch, limit, and side effect that matters. For a limit, use one
  break on each side.
- The script stops if the old text does not match exactly one time. It reports a build error apart: that
  proves nothing.
- **Only a test that passed or failed has a result.** Turn off fail-fast, and read the result of each test,
  for example with `go test -json`. A test that was skipped, not built, not started, or cut off by the time
  limit or by the crash of another test has no result: that is no proof against it. Run it alone, or in the
  configuration that turns it on.
- **A test catches a break only if it passes without the break,** in the same configuration and run the same
  way. Run the unchanged code first in each one that you use. A test that fails there has no result.
- Run only the tests of the area, with a time limit, because a break can cause an endless loop. Run a few
  breaks at the same time, but leave cores free for other work.

Then read the result in both directions:

| Result | Meaning |
|--------|---------|
| No test fails | A weak assertion or a gap. First check that the break is real: it can change nothing. |
| A test caught nothing | Perhaps it did not run, or no break aimed at it. Check that it ran, and write a break for its claim, before you judge it. |
| Two tests always fail together | Perhaps one repeats the other. Compare each assertion, and look for a break that only one of them catches. |

### Step 4: Decide

- **Fix** a weak assertion, if the behavior matters.
- **Merge** two tests that overlap in part: move the assertion that only one of them has.
- **Delete** a test if no real break makes it fail, or if a stronger test fails for each of its breaks.
- **Merge and delete only with a result** of each test involved for these breaks. With no result, keep the
  test and name it in the report.
- **Add** an assertion for a gap in important behavior, best in a test that already sets up the case.
  Leave a gap with a small effect, and list it in the report.
- **Keep** it in each other case, also a test that catches nothing alone but names a rule of the project
  that a failure elsewhere would not explain.

With `--dry-run`, show the proposal now and stop: ask nothing and apply nothing.

Otherwise ask about the critical tests in one question, with your recommendation. Apply the rest.

### Step 5: Check

1. Run the tests of the area. If CI uses a stricter mode, for example a race detector, run the tests that
   you changed in that mode too. Repeat a test that depends on time or on threads.
2. Run all breaks again, in the same configurations. Each break that was caught before is still caught, each
   fixed assertion catches its break, and each test that had a result and is still there has one again.
3. Compare the coverage by function, and explain each function that lost some.
4. Read the diff.

### Step 6: Report

Start with the bugs that you found in the code. Then:

- The tests before and after, and the breaks caught before and after, for the same list of breaks.
- Each deleted or merged test: its name, and the test that covers it now.
- Each fixed assertion: what it did not notice before.
- The tests that you treated as critical, the tests with no result, and the gaps that stay open.
- The files that you left alone because of earlier changes, with what you found in them.
- If the project has no rule for test cleanup, offer to write one with what you learned.
