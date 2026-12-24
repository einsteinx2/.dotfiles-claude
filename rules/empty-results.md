## An empty result is an answer only if the command worked

A command that failed and a search that found nothing can look the same: no output. Then "it does not
exist" is a guess, and the work goes on with a wrong fact.

When an empty result would count as an answer ("no such branch", "no matches", "nothing uncommitted"):

- Do not hide errors: no `2>/dev/null`, no `|| true`. If the error output is long, trim it, do not drop it.
- Check that the command succeeded. A pipe such as `| head` or `| tail` shows the exit status of its
  last program, not of the search. For `grep`, status 1 means no match, and 2 or more means an error.
- If the result is a surprise, or a decision depends on it, check it a second way before you report it.
  For example, list all branches and read the list, or search for something that you know is there.

Hidden errors are fine where the output does not matter, for example `command -v <tool> >/dev/null`.
