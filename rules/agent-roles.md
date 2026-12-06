## Subagent roles: model and effort

A role names a kind of work that a subagent does. Give a role to each Agent call by its work:

| Role | Agent calls |
|------|-------------|
| `implementer` | Each agent of `/cr-apply`. Each agent that does a work item of a plan. |
| `reviewer` | The one agent of `/cr`. |
| `deep-reviewer` | Each review agent of `/cr-deep`. |

An Agent call that does other work, for example a search, has no role.

Before each Agent call that has a role, find the model and the effort for the call. Find each
of the two separately. Use the first source that gives a value:

1. An argument of the skill call: `--model <alias>` or `--effort <level>`.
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
  Change no file for it. Tell the user: "To change this for good, type `/dotfiles-models`."

## Delegated implementation work

These rules apply when you give implementation work to subagents. The user decides when you
delegate, with an instruction or with a personal rule. If no instruction or rule applies, decide
yourself. A skill that starts its own agents, for example `/cr-apply`, follows its own steps
instead of these rules.

- Give the role `implementer` to each such Agent call.
- Give each agent one bounded piece of work. Give each agent its own worktree if two agents can
  write at the same time.
- Tell each agent to commit its work with `/commit` and not to run `/cr`. Run `/cr --fix`
  yourself after you integrate the work.
- Ask each agent for a short final report: the branch, the commits, the checks with their
  results, and the open problems.
- Keep the integration, the decisions, and the final report in the main session.
