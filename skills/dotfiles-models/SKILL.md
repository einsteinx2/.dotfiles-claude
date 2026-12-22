---
name: dotfiles-models
description: Set the model and the effort of the helper agents (subagents) with a guided setup. Asks plain questions, recommends values that fit the account, shows one summary, and writes the two personal files only after the user confirms. On a computer with the Codex CLI, it also asks whether the review after each change uses Codex, and the Codex model and effort of the Codex reviews. Then it sends the new values to the other open sessions on the computer. "show" prints the current setup; "reset" removes it.
disable-model-invocation: true
argument-hint: "[show | reset]"
---

Set the model and the effort that the helper agents (subagents) of Claude Code use. The person
answers questions and confirms one summary. You write the two personal files. The person edits
no file.

Arguments: `$ARGUMENTS`

- No argument: do the guided setup (steps 1 to 8).
- `show`: do step 1 and stop. Change no file.
- `reset`: do the reset (the section "Reset") and stop.
- Each other argument: say that the skill accepts `show`, `reset`, or no argument, and stop.

## Facts for this skill

**Terms.** Use these terms with the person, and explain each one in plain words the first time:

- **Helper agent**: a subagent. Claude starts it for one part of the work.
- **Main session**: the conversation that the person types in.
- **Role**: a kind of work that a helper agent does. There are three roles:
  - `implementer`: writes the code when Claude splits a large task.
  - `reviewer`: does the automatic review after each change (`/cr`).
  - `deep-reviewer`: the agents of the thorough review (`/cr-deep`).
- **Default for helper agents**: the model and the effort for each helper agent that has no
  other value.
- **Review after each change**: the review that the workflow runs after each change. It is
  `Claude` (`/cr --fix`) or `Codex` (the `/cr-codex` flow: Codex reviews, and a Claude helper
  agent fixes the valid findings). The default is `Claude`.
- **Codex roles**: the Codex reviews. They are not helper agents, and their values are Codex
  values, not Claude aliases:
  - `codex-reviewer`: the review of `/cr-codex`.
  - `codex-deep-reviewer`: the review of `/cr-deep-codex`.

**The config folder.** The config folder is `$CLAUDE_CONFIG_DIR` if that variable is set, and
`~/.claude` if it is not set. Find it once with `echo "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"`.
Below, `<config>` is the absolute path of this folder. Use absolute paths in each command.

**The two personal files.** Neither file is part of the dotfiles-claude repo.

1. `<config>/settings.json`. Its `env` block holds the default for helper agents:
   - `CLAUDE_CODE_SUBAGENT_MODEL`: a model alias, for example `"opus"`.
   - `CLAUDE_CODE_SUBAGENT_EFFORT`: an effort level, for example `"medium"`.

   The file can be absent. It can have no `env` block. It can be large: never print the full
   file, and never read it whole into the conversation. Read only the lines that you change.
2. `<config>/rules/agent-roles.local.md`: the role table and the text "When to delegate". The
   template is `examples/agent-roles.local.md` of the dotfiles-claude repo. The skill folder
   is a link. The Read tool removes `..` as text before it follows the link, so it does not
   reach the repo. Find the template with
   `realpath "${CLAUDE_SKILL_DIR}/../../examples/agent-roles.local.md"`. The role table holds
   only the exceptions to the default. An empty cell means "use the default". The section
   "Reviews by Codex" holds the line `Review after each change: <Claude or Codex>` and the
   table of the Codex roles. An empty cell of that table means "use the Codex default": the
   Codex profile `review`, then the config of Codex.

**The order of the values.** For each helper agent, the first source that gives a value wins:
a `--model` or `--effort` argument of a skill call, then a sentence of the person in the
conversation, then the row of the role in the role table, then the default for helper agents,
then the model and the effort of the main session.

**Values with no source.** These three facts decide what a helper agent uses if no file gives a
value. Use them in each table and in each sentence about an absent value:

- A helper agent with no model and no effort from a source uses the model and the effort of the
  main session.
- A helper agent with a model from a source, and no effort from a source, uses `medium`. It
  does not use the effort of the main session, and it does not use the `effortLevel` setting of
  Claude Code. Exception: an empty effort variable (`""`) changes this fact. Step 1 gives the
  details.
- A helper agent with an effort from a source, and no model from a source, uses the model of
  the main session with that effort.

**Model aliases.** Take the list of model aliases from the `model` parameter of your own Agent
tool. Take the list of effort levels from the `effort` parameter of the same tool. Use no other
list. If your Agent tool has no `effort` parameter, use `low`, `medium`, `high`, `xhigh`, `max`.

**Model strength.** To compare two models, rank the aliases by capability with your own
knowledge of the model family. The model of the main session is the model that your system
prompt states. If you cannot rank a model, treat it as stronger than the main session model.

**Codex values.** A Codex model is a Codex model ID, for example `gpt-6.3-astra`. A Codex effort
is one of `low`, `medium`, `high`, `xhigh`. Never offer a Claude alias for a Codex role, and never
offer a Codex model for a helper agent.

**Effort in plain words.**

- `low`: fast and cheap. Good for simple, clear work.
- `medium`: a balance of care and cost.
- `high`: more careful. Slower, and uses more tokens.
- `xhigh` and `max`: the most careful. The slowest, and they use the most tokens. Not each model
  has these levels.

**Read only selected fields.** The account data also holds the email address, the name, the
organization name, and account IDs. Read each source only with a `jq` filter that selects the
fields below. Never print the full output of `claude auth status --json`. Never print or store
the email address, the name, or the organization. If `jq` is not installed, use `python3` with
the `json` module, and select the same fields.

**Ask one question at a time.** Use the `AskUserQuestion` tool if the answers fit in it (at most
four answers). If not, ask with a numbered list in plain text. Use plain words.

**Recommended answers.** Mark exactly one answer as "(recommended)" in each question of steps 2
to 4 and of the section "Reviews by Codex". Each other answer stays available. The questions
about the account (the confirmation of the account line, the weekly use) have no recommended
answer. Use these rules, and no other reason:

- Step 2: the answer that the section "Step 2" names for the profile.
- The model of the default: "Same as my main session". For the "Pay for each token" profile,
  mark the model that is one step below the main session model. If no such model exists, mark
  "Same as my main session".
- The effort of the default: "No setting".
- The model and the effort of a role: "Use the default".
- Step 4: the answer that the section "Step 4" names.
- Reviews by Codex: the answer that the section "Reviews by Codex" names.

## Step 1: read the current setup

1. Find `<config>`.
2. Read the two variables of the default, and the two variables that override the choices:

   ```sh
   jq '{hasEnvBlock: has("env")} + (.env // {} | {CLAUDE_CODE_SUBAGENT_MODEL, CLAUDE_CODE_SUBAGENT_EFFORT, CLAUDE_CODE_SUBAGENT_MODEL_FORCE, CLAUDE_CODE_EFFORT_LEVEL})' "<config>/settings.json"
   ```

   - `hasEnvBlock` says if the file has an `env` block. The command shows only these four
     variables. The block can hold other variables, so never say that the block is empty.

   - Check first with `test -f "<config>/settings.json"`. If the file is absent, do not run
     `jq`. Each value is "not set".
   - If `jq` reports a parse error, tell the person that `settings.json` is not valid JSON. Stop,
     and change no file.
   - An empty value (`""`) of the model variable means "not set".
   - An empty value (`""`) of the effort variable is not the same as an absent variable. With
     it, a helper agent that has a model and no effort takes its effort from the effort
     settings of Claude Code (`effortLevel` and `modelSettings`, in each settings file that
     Claude Code reads). With no such setting, that agent uses `medium`. This skill does not
     calculate that value. Tell the person. Then treat the value as "not set" in the questions:
     step 6 names the removal of the key as a change, and step 7 and the reset remove the key.
3. Check the process environment too: `printenv CLAUDE_CODE_SUBAGENT_MODEL_FORCE CLAUDE_CODE_EFFORT_LEVEL`.
4. Check the role file:
   - `test -L "<config>/rules/agent-roles.local.md"`. If the file is a link, note it for step 5.
   - If the file exists, read it. Take each value of the role table, the line
     `Review after each change`, and each value of the table of the Codex roles. Keep each other
     section of the file, for example "When to delegate", for step 7.
   - Run `command -v codex`. Note if it prints a path.
5. Print one table, with one row for the default and one row for each role:

   | Role | Model | Effort |
   |------|-------|--------|
   | default for helper agents | `opus` (settings.json) | `medium` (settings.json) |
   | implementer | `opus` (default) | `medium` (default) |
   | reviewer | ... | ... |
   | deep-reviewer | `opus` (role table) | `high` (role table) |

   Give the source of each value in parentheses:
   - `settings.json`: the value of a variable, in the row of the default.
   - `role table`: a value of the role file.
   - `default`: a role takes the value of the row "default for helper agents".
   - `main session`: no file gives a model. Write the alias of the main session model, for
     example "`opus` (main session)". If no file gives an effort for such a row, write "same
     as the main session" for the effort.
   - `no setting`: a file gives the model of the row, and no file gives an effort. Write
     "`medium` (no setting)". Exception: if the effort variable is empty (`""`), write "from
     the Claude Code settings (empty effort variable)".

   Under the table, print the text "When to delegate" of the role file, or "Claude decides when
   to use helper agents."
6. If Codex is installed, or the role file holds a section "Reviews by Codex", print the line
   "Review after each change: <Claude or Codex>" (Claude if the line is absent) and one table
   for the Codex roles:

   | Codex role | Model | Effort |
   |------------|-------|--------|
   | codex-reviewer | Codex default | `high` (role file) |
   | codex-deep-reviewer | Codex default | Codex default |

   If the line says Codex and Codex is not installed, say that the workflow cannot run Codex on
   this computer.
7. If the argument is `show`, stop here.

## Account guidance (between step 1 and step 2)

Read the account before the first question. Use it to recommend and to warn. The person still
makes each choice.

1. Read the plan:

   ```sh
   claude auth status --json | jq '{subscriptionType, planTier, authMethod, apiProvider}'
   ```

2. Find the internal file. If `CLAUDE_CONFIG_DIR` is set, use `<config>/.claude.json` if it
   exists. If not, use `~/.claude.json`. The file and each field are optional. Read only these
   fields:

   ```sh
   jq '{planDisplayName: .oauthAccount.planDisplayName, organizationType: .oauthAccount.organizationType, hasExtraUsageEnabled: .oauthAccount.hasExtraUsageEnabled, seatTier: .oauthAccount.seatTier, weeklyUse: .cachedUsageUtilization.utilization.seven_day.utilization, weeklyReset: .cachedUsageUtilization.utilization.seven_day.resets_at}' "<internal file>"
   jq '(.additionalModelCostsCache // {}) | map_values({inputTokens, outputTokens})' "<internal file>"
   ```

   `weeklyUse` is the percent of the weekly limit in use. The second command gives the price of
   each model for each token type.
3. Put the account in one profile. If the first command fails, or `authMethod` is absent or
   `null`, use the "Unknown" profile. Otherwise, use the first row that matches:

   | Profile | How to find it | Guidance |
   |---------|----------------|----------|
   | Pay for each token | `authMethod` is not `claude.ai`, or `apiProvider` is not `firstParty` | Each token costs money. Recommend a cheaper model than the main session for the helper agents. If the price data is there, show the price ratio between the models. |
   | Large plan | `planTier` is `max_5x` or `max_20x` | Offer each model with no warning. If the weekly use is below 50%, say that a stronger model also fits in the limit. Say that a smaller model for the helper agents saves a part of the limit. |
   | Small plan | `subscriptionType` is `pro` | Recommend "Same as my main session". Warn on each model that is stronger than the main session model. |
   | Unknown | Each other value, or a command that fails | Use the guidance of the small plan. Tell the person that the skill did not recognize the plan. |

4. Print one line, for example: "Your account: Max 20x. Weekly limit in use: 2%." Name the plan
   from `planTier` (`max_20x` is "Max 20x", `max_5x` is "Max 5x") or from `subscriptionType`
   (`pro` is "Pro"). For the "Pay for each token" profile, say "Your account pays for each
   token." For the "Unknown" profile, say "The skill did not recognize your plan."
5. Ask the person to confirm the line. If the person corrects it, use the profile that fits the
   answer of the person.
6. If the weekly use is not known, ask one question: "About how much of your weekly limit do you
   use?" Answers: "Less than half", "About half", "Most of it", "I do not know". Treat "Less
   than half" as low weekly use.
7. If the profile is "Large plan", the weekly use is low, and the main session runs on a small
   model, say that `/model` offers a stronger model for the main session. Do not change the
   main session. This skill sets the helper agents only.

## Step 2: ask how much control the person wants

Ask: "How do you want to choose the model of the helper agents?" Answers:

1. "Same as my main session": the helper agents use the model of the main session. No extra
   token use, no surprise. Recommended for the "Small plan", "Unknown", and "Large plan"
   profiles.
2. "One model for all helper agents": two questions, the model and the effort. Recommended for
   the "Pay for each token" profile.
3. "A choice for each role": first the default, then one model question and one effort question
   for each role.

## Step 3: ask for the values

Each question says what the role does, in the words of "Terms". Each answer has one line of
advantage and cost:

- A stronger model finds more problems, and uses more of the plan limit (or costs more money).
- A higher effort is more thorough, slower, and uses more tokens.

Do these steps for the answer of step 2:

- **"Same as my main session"**: ask no question. The default and each role row become empty.
- **"One model for all helper agents"**: ask for the model of the default, then for its effort.
  Each role row becomes empty.
- **"A choice for each role"**: ask for the model and the effort of the default. Then, for each
  role in the order `implementer`, `reviewer`, `deep-reviewer`, ask for its model and then its
  effort. The first answer of each role question is "Use the default".

For each model question, the answers are the aliases of your Agent tool. For the model of the
default, add the answer "Same as my main session" first. For each effort question, the answers
are the effort levels of your Agent tool, in the words of "Effort in plain words". For the
effort of the default, add the answer "No setting" first, and say what it gives from "Values
with no source". If a question has more than four answers, use a numbered list in plain text.

**Guard for a model outside the plan.** On some plans, a model is not part of the plan, and each
use costs money as extra usage. If the profile is not "Large plan", and the person selects a
model that is stronger than the main session model, do these steps before the next question:

1. Say that this model can cost money outside the plan on this type of account.
2. Tell the person to check the model in `/model` and the limits in `/usage`.
3. If `hasExtraUsageEnabled` is `true`, say that a charge is possible at once.
4. Ask for a separate "yes" for this one model. If the answer is not "yes", ask the model
   question again.

## Step 4: ask when Claude uses helper agents

First print the section "When to delegate" of the template: it is the text that the answer "Mostly
the main session" writes. Then ask: "When should Claude give work to helper agents?" Answers:

- "Mostly the main session": the printed text. Recommended: each helper agent uses tokens to learn
  the task again.
- "Let Claude decide, with no rule."
- "My own sentence." Then ask for the sentence.

If the role file already holds a section "When to delegate", compare the whole section with the
texts below. Ignore differences of spaces and line breaks only.

- It is the same as the template: add no answer.
- It is the same as the old template text below: add the answer "Keep my current text", and keep
  "Mostly the main session" as the recommended answer.
- It is any other text, also a changed copy of the old template text: add the answer "Keep my
  current text" as the first one, and mark only that answer as recommended.

The old template text:

```markdown
- If the task is a plan with two or more work items, act as the coordinator. Give each work
  item to an agent. Run the agents one at a time, unless each agent works in its own git
  worktree.
- If the task is one small change, do it in the main session.
```

## Reviews by Codex (between step 4 and step 5)

Do this section only if Codex is installed (step 1). If it is not installed, ask no question, and
keep the section "Reviews by Codex" of the role file as it is.

1. Ask: "Who does the review after each change?" Answers:
   - "Claude (`/cr --fix`)".
   - "Codex (`/cr-codex`): Codex reviews, and a Claude helper agent fixes the valid findings.
     This uses the Codex subscription for the review."

   Mark the current value of the role file as recommended. If the role file has no such line,
   mark "Claude". Never mark "Codex" for a person who did not choose it before.
2. Ask for the Codex role `codex-reviewer`, then for `codex-deep-reviewer`. Ask the second role
   also if the answer of item 1 is Claude: `/cr-deep-codex` uses it when the person calls it.
   For each role, ask two questions:
   - The model: "Use the Codex default", or "A Codex model ID". For the second answer, ask for
     the ID in plain text.
   - The effort: "Use the Codex default", `low`, `medium`, `high`, or `xhigh`. Use the words of
     "Effort in plain words". Say that the Codex levels are not the Claude levels: the same word
     can cost a different amount.

   If the cell of the role file holds a value, add a first answer "Keep the current value", and
   mark it as recommended. If not, mark "Use the Codex default".

## Step 5: validate

Check each item. Fix a problem with the person before step 6. Never write a value that fails a
check.

1. Each model is an alias of the `model` parameter of your Agent tool.
2. Each effort is a level of the `effort` parameter of your Agent tool. If a value is `xhigh` or
   `max`, say that not each model has this level. Make no other claim about what Claude Code
   does with such a level.
3. Run `claude --version`. The output is for example `2.1.337 (Claude Code)`. If the version is
   lower than 2.1.315 and the default has an effort, say that Claude Code ignores the effort
   variable before 2.1.315, and that `claude update` installs a newer version. The role table
   works on each version.
4. If `CLAUDE_CODE_SUBAGENT_MODEL_FORCE` or `CLAUDE_CODE_EFFORT_LEVEL` is set (in step 1), say
   that this variable overrides the choices of this skill, and where it is set.
5. For each role or default whose model is stronger than the main session model, say that this
   role uses the plan limit faster.
6. If the role file is a link (step 1), say that the file must be a plain file. Ask the person
   to remove the link, or to keep the role file as it is. If the person keeps the link, do not
   write the role file in step 7.
7. Each Codex effort is one of `low`, `medium`, `high`, `xhigh`. Each Codex model ID is one word
   with no space and no `|`.
8. If the review after each change is Codex, check that the Codex skill `cr` is linked:
   `test -f ~/.agents/skills/cr/SKILL.md` or `test -f "${CODEX_HOME:-$HOME/.codex}/skills/cr/SKILL.md"`.
   If neither file exists, say that the review stops until the person links it, and give the
   command from the README of the repo:
   `ln -s <repo>/codex/skills/cr ~/.agents/skills/cr`. Find `<repo>` with
   `realpath "${CLAUDE_SKILL_DIR}/../.."`.

## Step 6: confirm

1. Print one plain sentence for each changed value, with the old and the new value. Example:
   "The reviewer now uses `sonnet` instead of the default (`opus`)." Also print one sentence for
   each value that stays the same, and one sentence for the text "When to delegate". If the
   section "Reviews by Codex" ran, also print one sentence for the review after each change, and
   one for each Codex value. If the effort variable is empty now and gets no value, say that the
   write removes it, and say what a helper agent with a model and no effort then uses
   (`medium`).
2. Say that the skill sends the new values to each other session on this computer after the
   write. A helper agent that runs in such a session keeps its values.
3. Ask one yes-or-no question: "Write these changes?"
4. If the answer is not "yes", say that no file changed, and stop.

Write nothing before the person says yes.

## Step 7: write

1. **Back up.** Make the folder `<config>/backups/dotfiles-claude/<timestamp>/`. Use
   `date +%Y%m%d-%H%M%S` for `<timestamp>`. Copy `settings.json` and the role file into it, if
   they exist.
2. **Change `settings.json`.** Change only the two variables. Keep each other key, the order,
   and the format of the file.
   - If the file is absent, write a new file with only an `env` block that holds the variables
     that have a value. If no variable has a value, do not make the file.
   - If the file exists, find the lines to change with `grep -n` (for example the line of
     `"env"`). Read only that part of the file with the Read tool (`offset` and `limit`). Then
     change it with the Edit tool.
   - Set a variable that has a value. Remove the key of a variable that has no value. Do not
     write an empty value.
   - If the file has no `env` block and a variable has a value, add an `env` block as the first
     key of the top-level object.
   - Keep the commas correct when you add or remove a line.
3. **Check `settings.json`.** If the file is still absent, because no variable has a value, skip
   this step and go to the role file. Else run both checks:

   ```sh
   jq empty "<config>/settings.json"
   diff <(jq -S 'del(.env.CLAUDE_CODE_SUBAGENT_MODEL, .env.CLAUDE_CODE_SUBAGENT_EFFORT) | if .env == {} then del(.env) else . end' "<backup>/settings.json") <(jq -S 'del(.env.CLAUDE_CODE_SUBAGENT_MODEL, .env.CLAUDE_CODE_SUBAGENT_EFFORT) | if .env == {} then del(.env) else . end' "<config>/settings.json")
   ```

   The first check proves valid JSON. The second check proves that no other key changed; it
   must print nothing. Skip the second check if there was no file before. If a check fails,
   copy the backup back to `<config>/settings.json`, report the problem, and stop. If there was
   no file before, remove the new file instead of the copy.
4. **If the write is denied.** If the permission system or the person denies the change of
   `settings.json`, change nothing more in that file. Print the two lines, and tell the person
   to paste them in the `env` block of `<config>/settings.json`:

   ```json
   "CLAUDE_CODE_SUBAGENT_MODEL": "<model>",
   "CLAUDE_CODE_SUBAGENT_EFFORT": "<effort>"
   ```

   Print only the lines that have a value. If a variable must go away, tell the person to remove
   its line. Then continue with the role file.
5. **Write the role file.** Read the template. Write `<config>/rules/agent-roles.local.md` in
   the form of the template:
   - The heading and the first sentence of "My role table".
   - The table, with the three rows of the template: `implementer`, `reviewer`, and
     `deep-reviewer`. Leave a cell empty if the role uses the default.
   - The section "Reviews by Codex", in the form of the template: the line
     `Review after each change: <Claude or Codex>`, the sentence, and the table with the rows
     `codex-reviewer` and `codex-deep-reviewer`. Leave a cell empty for "Use the Codex default".
     If the section "Reviews by Codex" of this skill did not run, copy the old section as it
     was, or leave the section out if the old file has none.
   - The section "When to delegate": the current text of the person for "Keep my current text",
     the text of the template for "Mostly the main session", or the sentence of the person.
     For "Let Claude decide, with no rule", write the one line "- Decide yourself when to give work to helper agents."
   - Each other section of the old file, as it was.
   - Make the folder `<config>/rules/` if it is absent.
   - Exception: write no role file if there is no role file now, each cell of both tables is
     empty, the review after each change is Claude, and the answer of step 4 is "Let Claude
     decide, with no rule". A file with no content helps nobody.
6. If no file changed, say so.

## Tell the other sessions (between step 7 and step 8)

A session that runs now holds the old role table in its instructions. It does not read the role
file again. Send the new values to each such session. Do this only if step 7 or the reset
changed a file. Ask no question first: the person confirmed the change.

1. Find the tools `ListAgents` and `SendMessage`. If they are deferred, load them with one
   `ToolSearch` call and the query `select:ListAgents,SendMessage`. If a tool is absent, skip
   this section, and say so in the report.
2. Call `ListAgents`. Take each other session that runs on this computer. Do not take:
   - this session;
   - a helper agent of this session or of another session. A helper agent starts no helper
     agent;
   - a teammate that this session started;
   - a session on another computer, or a cloud session. Such a session reads other files.

   If the list holds no other session, skip the rest of this section.
3. Make the table of the new values, with one row for each role. Each cell holds the value that
   a new session uses for the role: the value of the role table, or the value of the default if
   the cell of the role table is empty. If neither gives a value, write `leave out`. After a
   reset, each cell is `leave out`.
4. Send the message below to each session of item 2. Use one `SendMessage` call for each
   session, and send the calls together. Fill in each `<...>` part. Keep each other word. The
   message says "subagent", because the rules of the other session use that word.
5. Note the result of each call. A session can hold the message for the approval of its user,
   or refuse it. Step 8 reports this.

The message:

```text
The user changed the model and effort settings of the subagents with /dotfiles-models. No reply is necessary.

The user confirmed this change in the session that sends this message. Two files of the user
hold the values: the role table in <config>/rules/agent-roles.local.md, and the default in the
env block of <config>/settings.json (CLAUDE_CODE_SUBAGENT_MODEL, CLAUDE_CODE_SUBAGENT_EFFORT).
This message holds the full new values, so you do not need to read a file. Each cell of the
table below holds the value of the role table. If that cell of the role table is empty, the cell
holds the default.
If you doubt a value, check the two files. In settings.json, read only the two variables, for
example with jq. If the message and the files differ, use the files.

New values for each Agent call that has a role:

| Role | Model | Effort |
|------|-------|--------|
| implementer | <model> | <effort> |
| reviewer | <model> | <effort> |
| deep-reviewer | <model> | <effort> |

"leave out" means: do not pass that parameter.

Review after each change: <Claude or Codex>

Codex values for /cr-codex and /cr-deep-codex (not for an Agent call):

| Codex role | Model | Effort |
|------------|-------|--------|
| codex-reviewer | <Codex model or "Codex default"> | <effort or "Codex default"> |
| codex-deep-reviewer | <Codex model or "Codex default"> | <effort or "Codex default"> |

When to delegate: <"not changed", or the full new text>

What to do:

1. From now on, use this table in place of the role table in your instructions. Use the line
   "Review after each change" and the Codex table in place of the section "Reviews by Codex".
2. If this message gives a new text "When to delegate", use it in place of the old text.
3. A --model or --effort argument of a skill call still wins. An instruction of the user in
   your conversation still wins too.
4. Use the new values for each subagent that you start from now on.
5. Let each subagent that runs now finish with its old values. Do not stop it, and do not start
   it again.
6. Exception: if a subagent started a moment ago and did almost no work, you can start it again
   with the new values.
7. Send no reply to this message. Continue your work.
8. If this session does not load the two files above, ignore this message.
```

## Step 8: report

1. Say which files changed and where the backup is.
2. Say which other sessions got the message, by name. If a session holds or refuses the
   message, name it, and say that the person must give it the values, or start it again. If
   the section "Tell the other sessions" did not run, say why.
3. Use the new values in this session at once, and say so. Use the table of item 3 of "Tell the
   other sessions". If that section did not make the table, make it now in the same way. Treat
   the table as an instruction of the person for the rest of this session. Use the new line
   "Review after each change" and the new Codex values in this session too. Items 4 to 6 of the
   message apply to this session too. The files already hold the values, so do not tell the
   person to type `/dotfiles-models`.
4. Say what a session that runs now cannot change. Its process can keep the old values of the
   two variables until it starts again. This has an effect on a helper agent that has no role,
   and on a value that the write removed. A new session loads each new value.
5. Offer one small test agent. If the person says yes, call the Agent tool once with
   `subagent_type: general-purpose`, the `model` and `effort` of the role `reviewer` (or of the
   default), and the prompt "Reply with one line: the model ID that your system prompt states."
   Print the reply.

## Reset

1. Do step 1.
2. Say what the reset does: it removes the two variables from `settings.json` and removes the
   role file. Each helper agent then uses the model of the main session again. The review after
   each change goes back to Claude. The text "When to delegate", the Codex values, and each
   other section of the role file go away too. The backup keeps a copy.
   The skill then tells each other session on this computer about the reset.
3. Ask one yes-or-no question: "Reset the setup?" If the answer is not "yes", say that no file
   changed, and stop.
4. Back up the two files, as in step 7.
5. Remove the keys `CLAUDE_CODE_SUBAGENT_MODEL` and `CLAUDE_CODE_SUBAGENT_EFFORT` from the `env`
   block of `settings.json`, as in step 7. Run the checks of step 7. If the write is denied,
   tell the person which two lines to remove. If the file is absent or holds neither key, skip
   this item.
6. Remove `<config>/rules/agent-roles.local.md`. If it is a link, remove only the link. If the
   file is absent, skip this item.
7. If a file changed, do the section "Tell the other sessions". In the message, write for "When
   to delegate": "The role file is gone. Decide yourself when to give work to subagents."
   Write `Claude` for the review after each change, and "Codex default" in each cell of the
   Codex table.
8. Report as in step 8, items 1 to 4.

## Rules

- Write no file before the person confirms in step 6 or in the reset.
- Change no file other than the two personal files and the backup folder.
- Send a message to another session only after a write changed a file. Send it only to a
  session on this computer, and send only the message of "Tell the other sessions".
- Never change the main session model. Never run `/model`.
- Never print the full `settings.json` or the full account data.
- Never write a model or an effort that failed a check of step 5.
