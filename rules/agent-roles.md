## Subagent roles: model and effort

A role names a kind of work that a subagent does. Give a role to each Agent call by its work:

| Role | Agent calls |
|------|-------------|
| `implementer` | Each agent of `/cr-apply`. Each agent that does a work item of a plan. |
| `reviewer` | Each agent that reviews one change, for example the work of an `implementer`. |
| `deep-reviewer` | Each review agent of `/cr-deep`. |

An Agent call that does other work, for example a search, has no role. `/cr` is not an Agent
call. It runs as a forked skill and always uses the model and the effort of the session.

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
