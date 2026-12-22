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

Work in the main session by default. Use agents when the pieces are independent and large, or when
the work would fill the context with output that you do not need later. The number of work items
alone is not a reason.

In a long plan whose steps depend on each other, stay in the main session. Hand off a step only when
it is very large.

A skill or a rule that starts its own agents, for example a review, still does so.
