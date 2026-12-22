## Subagent roles: model and effort

A role names a kind of work that a subagent does. Give a role to each Agent call by its work:

| Role | Agent calls |
|------|-------------|
| `implementer` | Each agent of `/cr-apply`. The fix agent of `/cr-codex`. Each agent that does a work item of a plan. |
| `reviewer` | The one agent of `/cr`. |
| `deep-reviewer` | Each review agent of `/cr-deep`. |

An Agent call that does other work, for example a search, has no role.

The section "Reviews by Codex" of the role file holds the rows `codex-reviewer` and
`codex-deep-reviewer`. They are Codex values for `/cr-codex` and `/cr-deep-codex`, not for an
Agent call. Never pass them to the Agent tool.

Before each Agent call that has a role, find the model and the effort for the call. Find each
of the two separately. Use the first source that gives a value:

1. An argument of the skill call: `--model <alias>` or `--effort <level>`. The `--model` and
   `--effort` of `/cr-codex` are for Codex, not for its fix agent.
2. An instruction of the user in this conversation.
3. The row of the role in the role table of the user, if your instructions hold a role table.
4. No value. Leave the parameter out of the Agent call. Claude Code applies its own default.

Rules:

- Pass each value as the `model` or `effort` parameter of the Agent call. A model is one of
  the aliases that the Agent tool accepts, for example `sonnet`, `opus`, `haiku`, or `fable`.
- Never pass a model or an effort that sources 1 to 3 do not give.
- Do not use `subagent_type: "fork"` for a call that has a role. A fork always uses the model
  and the effort of the session.
- After the agents report, print one line: `Agents: <role> on <model>, effort <effort>`. Write
  `default` for a value that you did not pass.
- An instruction of the user in the conversation changes the values for this session only.
  Change no file for it. Tell the user: "To change this for good, type `/dotfiles-models`." If the
  user asks for a new default ("from now on", "always"), invoke that skill with the request.

`/dotfiles-models` can change the role table while your session runs. It then sends the new
values in a message from another session. If you receive such a message:

- Use its values in place of the role table, for each Agent call from then on.
- Use its line "Review after each change" and its Codex table in place of the section "Reviews
  by Codex" of the role file. If the line says `Codex`, read the role file before the next
  review step of `workflow.md`. Use Codex only if the file also says `Codex`. A line that says
  `Claude` needs no check.
- If you doubt a value, read the two files that the message names. In `settings.json`, read
  only the two variables. An empty cell of the role table takes the value of `settings.json`.
  If the message and the files differ, use the files.
- Let each agent that runs finish with its old values. Do not stop it or start it again. You
  can start an agent again only if it started a moment ago and did almost no work.
- Send no reply. Continue your work.

## Delegated implementation work

These rules apply when you give implementation work to subagents. The user decides when you
delegate, with an instruction or with a personal rule. If no instruction or rule applies, decide
yourself. A skill that starts its own agents, for example `/cr-apply`, follows its own steps
instead of these rules.

- Give the role `implementer` to each such Agent call.
- Give each agent one bounded piece of work. Give each agent its own worktree if two agents can
  write at the same time.
- Add the block "Tool rules" of `bash-tool.md` ("Subagents") to each prompt, verbatim. Subagents
  make most of the Bash calls, and a command that breaks those rules stops the work with a
  permission prompt.
- Tell each agent to run only the tests of the code that it changes, and no full test suite. Run
  the full suite yourself, one time, after you integrate the work.
- Tell each agent to commit its work with `/commit` and not to run `/cr`. Do the review step of
  `workflow.md` yourself after you integrate the work, within its two rounds.
- Ask each agent for a short final report: the branch, the commits, the checks with their
  results, and the open problems.
- Keep the integration, the decisions, and the final report in the main session.
