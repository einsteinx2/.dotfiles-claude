## New tests: write them well, and prove that they can fail

A test earns its place if a realistic mistake in the code makes it fail. Apply this to each test that
you add or change, before you commit it. Old tests are the work of `/cleanup-tests`, not of this rule.

**Write it**

- Assert each thing that the name of the test says.
- Do not assert only what a mock was told to answer. A mock is fine if the code does something with it.
- Make sure that the test reaches its case: no earlier return, no empty list in a loop of assertions, no
  assertion in a callback that may never run.
- Write the expected value by hand. Do not compute it with a copy of the code.
- Add no test for a constant, a plain getter, or a library, or for a mistake that another test already finds.
- Use the cheapest level that can find the mistake. A browser or UI test is for what only it can show.
- Use no real sleep: use a fake clock, or wait for the signal.

**Prove it**

- Break the code in the one or two ways that matter most for the test, one at a time, and run only that
  test. It must fail, at the assertion that you expect. A build error, a skip, or a crash proves nothing.
- The finished test must also pass on the correct code, run the same way. A test that always fails proves
  nothing.
- For a bug fix, the break is the code without the fix. A failure that you saw before you wrote the fix
  counts, if you did not change the test after it.
- One break can prove several tests or cases together.
- For a slow test (a browser, a Simulator, a real stack), do this only for a new test, with one break for
  its main claim.
- If the test passes with the break, first check that the break changes the behavior. Then correct the test.
- No proof is necessary for a test that you only move, rename, or format.

**Break the code safely**

- Never break the working tree. Someone can edit the same file during the test, and a session that stops
  leaves the break in the code.
- Use an overlay of the build tool if it has one (`go test -overlay`). Else use a copy of the project in the
  temporary directory, with your changes that are not committed. Delete the copy after the proof.
- Never run broken code against a real service or real data.

If you cannot prove an important test, say so in the report, with the reason. Else do not mention the proof.
