## My role table

Each row is optional. An empty cell means "use the default".

| Role          | Model | Effort |
|---------------|-------|--------|
| implementer   |       |        |
| reviewer      |       |        |
| deep-reviewer | opus  | high   |

## Reviews by Codex

Review after each change: Claude

Each row is optional. The values are Codex values. An empty cell means "use the Codex default".

| Role                | Model | Effort |
|---------------------|-------|--------|
| codex-reviewer      |       |        |
| codex-deep-reviewer |       |        |

## When to delegate

- If the task is a plan with two or more work items, act as the coordinator. Give each work
  item to an agent. Run the agents one at a time, unless each agent works in its own git
  worktree.
- If the task is one small change, do it in the main session.
