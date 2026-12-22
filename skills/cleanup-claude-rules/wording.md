# Wording for current models

People often wrote a rule to push an older model. A current model follows a plain sentence, so the
old wording has a cost: the model applies the rule too widely, or does work that nobody needs.

Look for the signs in the table. Look at the whole rule, not only at the word that matches.

| Sign | Proposal |
| ---- | -------- |
| Pressure with no reason: several rules with `MUST`, `NEVER`, `ALWAYS`, or `CRITICAL` in capitals | The same rule as a plain sentence, with its reason if you know it |
| General encouragement: "be thorough", "do not be lazy", "think step by step" | Delete |
| A check that names nothing: "double-check your work" | Name the check, or delete |
| A standing order to delegate: "always use subagents" | Say when an agent is worth its cost |
| A workaround for a model that is retired, or for a failure that the current models do not show | Delete |
| "Ask first" for a whole category that includes routine work that is easy to undo | Name the actions that need the question |
| Text that is relative to an old version: "now", "no longer", "also counts" | State the present rule |
| A long list of prohibitions with no reasons | Describe the result that you want, and keep each prohibition that has a reason |

Do not propose a change for these:

- A safety rule, or a question before an action that is destructive, hard to undo, or visible to
  other people. Emphasis on such a rule can stay.
- A choice of the user. It is a preference and not a workaround. Examples are a controlled language
  such as Simplified Technical English, the tone, when to delegate, and when to ask first.
- A date, an incident, or a number that tells why a rule exists or until when a fact holds.
- A prohibition that has a reason, or that answers a failure that someone saw.
- An exact command or an exact order of steps, where only one order is safe.
- A rule that is only long. Length alone is not a sign.

If the origin of a rule is not clear, look at its history in the repository that holds the file, after
you resolve a symlink: `git -C <directory of the file> log -S '<text>' -- <file name>`. If it stays
unclear if the rule is a workaround or a choice, keep the rule.
