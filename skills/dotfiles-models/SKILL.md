---
name: dotfiles-models
description: Set, for good, the model and the effort of Claude's helper agents (subagents) - coding, the review of each change, the deep review - and whether Claude or Codex reviews each change. With no argument it asks two or three questions on one screen. A sentence applies at once, for example "reviews on high" or "use Sonnet for coding". "show", "undo", and "reset" do what they say. Use it when the user asks to change these values as a default or from now on, not for a change of one session or of the main session model.
argument-hint: "[what you want | show | undo | reset]"
---

Set the model and the effort of the helper agents. The script `models.py` of this skill reads and
writes the two personal files. Never edit them yourself, and never print `settings.json`.

Arguments: `$ARGUMENTS`

| Arguments | Do |
|---|---|
| none | "The questions" |
| `show`, `undo`, `reset` | Run `python3 "${CLAUDE_SKILL_DIR}/models.py" <word>`. After `show`, print the output above the line `--- for the skill` and stop. After `undo` or `reset`, go to "After a change". Ask nothing first: `undo` also takes back a `reset` or another `undo`. |
| anything else | "A sentence" |

If the user asked in the conversation and typed no command, treat the request as the arguments.

## The questions

1. Run `python3 "${CLAUDE_SKILL_DIR}/models.py" show`. Read its lines `current ...`,
   `recommended preset`, `offer fable`, and `codex installed`. Do not print them.
2. If `current model` is not `none`, print the output above the line `--- for the skill` first, so that
   the user sees what they have.
3. Ask all the questions below in **one** `AskUserQuestion` call. Ask nothing before it and
   nothing about the account.

**Question 1, header "Model": "Which model should Claude's helpers use? They write code and review
it. It does not matter which model you chat with."**

- **Opus:** "Best for most people. Strong at code and at reviews."
- **Sonnet:** "Uses less of your limit. Fine for simple code, but reviews can miss more."
- **Fable**, only if `offer fable` is `yes`: "The largest model. Much slower, and it can cost extra
  money. In our review test it found no more than Opus."

Mark Opus as "(Recommended)" and put it first. Never recommend the model of this session, and never
offer "the same as this session": people switch models for a moment, and the helpers would stay on it.

**Question 2, header "Effort": "How thorough should they be?"**

- **Save usage** (`light`): "Medium effort for everything. Fastest, but reviews miss more: 14 of 56
  real problems found in our test."
- **Balanced** (`balanced`): "Reviews on high. They found 23 of the 56, and took about 14 minutes
  instead of 9."
- **Thorough** (`thorough`): "Coding and reviews on high, the deep review on extra high. Slowest, and
  uses the most."

Mark the `recommended preset` as "(Recommended)" and put it first.

**Question 3, header "Reviewer", only if `codex installed` is `yes`: "Who reviews each change?"**

- **Claude:** "Uses your Claude plan."
- **Codex:** "A second model family looks at the code. Uses your Codex plan. Claude then fixes what
  it finds."

Mark no answer as recommended. Put the present reviewer first.

**A present setup.** Add "(current)" to the answer that the user has now. If `current model` or
`current preset` is `custom`, add the answer "Keep my own mix" to that question.

Then:

- An answer that the user typed is a sentence: read it as "A sentence" says.
- "Keep my own mix", or an answer that is already current, needs no argument in the next step.
- If the user gave no answer or closed the dialog, change nothing and stop.
- If `AskUserQuestion` is not available, print the same questions as one numbered list.

Go to "Write".

## A sentence

Turn the sentence into the arguments of "Write". Ask no question about a part that the sentence does
not name: it stays as it is. Examples:

| Sentence | Arguments |
|---|---|
| "use Opus" | `model=opus` |
| "Sonnet for coding" | `implementer.model=sonnet` |
| "reviews on high, deep reviews on extra high" | `reviewer.effort=high deep-reviewer.effort=xhigh` |
| "thorough, but Codex does the reviews" | `preset=thorough review=codex` |
| "Codex reviews on high" | `review=codex codex-reviewer.effort=high` |
| "ask me before you use helpers" | `delegate='Ask the user before you give work to an agent.'` |

"Reviews" with no other word means the Claude rows. If Codex reviews each change now, say in the report
that this value does not change the Codex reviews, and name the sentence that does.

If you cannot tell what one word means, ask one short question about it.

## Write

1. Check each model of the arguments, but not a Codex model, `model=session`, or `-`:
   - It must be an alias that the `model` parameter of your Agent tool accepts, such as `opus`. If it
     is not, name the aliases and stop.
   - If it is Fable, and the user did not have it before, ask one yes-or-no question: "Fable can cost
     extra money on your plan. Use it?" If the answer is not yes, ask for another model.
   - If it is Haiku, write it, and say in the report that Haiku is weak at code and at reviews.
   - If it is not Opus, Sonnet, or Haiku, start one agent on it with the prompt "Reply with OK". If the
     call fails, say that the account cannot use the model, and ask for another one.
2. Run `python3 "${CLAUDE_SKILL_DIR}/models.py" set <name>=<value>...`. Quote a value with a space. Ask
   for no confirmation: the user just chose, and `undo` takes it back.

   | Name | Value |
   |---|---|
   | `model` | An alias for every Claude helper. `session` means the model of each session: only if the user asks for exactly that, after you say why it is a risk. |
   | `preset` | `light`, `balanced`, `thorough` |
   | `review` | `claude`, `codex` |
   | `<role>.model`, `<role>.effort` | One role: `implementer` (coding), `reviewer` (each change), `deep-reviewer`, `default` (each other helper), `codex-reviewer`, `codex-deep-reviewer`. An effort is `low`, `medium`, `high`, `xhigh`, or `max` (no `max` for Codex). `-` empties the cell. |
   | `delegate` | When Claude uses helpers. `default` is the text of the template. |

3. If the script exits with 3, this is a first setup and the output names what is missing: `model`,
   `preset`, or both. It also has the lines `recommended preset` and `offer fable`. Ask only question 1,
   question 2, or both, then start again at step 1 with all arguments. Do not check a model again that
   already passed step 1.
4. If it exits with 1 or 2, show the error and stop. Do not edit a file by hand to get past it.

## After a change

1. If the output is an error or says `No file changed`, show it and stop. Otherwise print the output
   above the line `--- message for the other sessions ---`.
2. Tell the other sessions. Load `ListAgents` and `SendMessage`
   with `ToolSearch` if they are deferred. Send the text between the two `---` lines, unchanged, to each
   other session **on this computer**, in one round of calls. Leave out this session, each helper
   agent, each teammate, and each session of another computer or of the cloud. If a tool is missing, say that open
   sessions need a restart.
3. Use the new values in this session too, from now on. A helper that runs now keeps its values.
4. End with one or two lines: how many open sessions got the values, each session that did not get
   them, and "To take it back: `/dotfiles-models undo`."

Never change the model of the main session.
