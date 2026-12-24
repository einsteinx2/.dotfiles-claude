## An empty result is an answer only if the command worked

A command that failed and a search that found nothing can look the same: no output. Then "it does not
exist" is a guess, and the work goes on with a wrong fact.

When an empty result would count as an answer ("no such branch", "no matches", "nothing uncommitted"):

- Do not hide errors with `2>/dev/null`. If the error output is long, trim it, do not drop it.
- Check that the command succeeded. These forms hide that it failed:
  - `<search> 2>/dev/null | head`: a pipe gives the exit status of its last program. With `| wc -l`, a
    failure prints `0`.
  - `<search> || true`: a failure counts as a success.
  - `<search> 2>/dev/null || echo "not found"`: each failure reads as "not found".
  - `<command> 2>&1 | grep error`: `grep` can drop the message of the failure. Read the exit status of the
    command itself: run it without the pipe, or read `${PIPESTATUS[0]}` in bash or `$pipestatus[1]` in zsh
    directly after the pipe. `set -o pipefail` is not enough: a `grep` with no match also gives 1.
- For `grep`, status 1 means no match, and 2 or more means an error.
- In a command with several steps, one step can fail while the others print output. Look at the result of
  each step.
- If the result is a surprise, or a decision depends on it, check it a second way before you report it.
  For example, list all branches and read the list, or search for something that you know is there.

Hidden errors are fine where the output does not matter, for example `command -v <tool> >/dev/null`.

A hook adds a note to an empty result of these forms. It does not see each case, so follow the rule without
it too.
