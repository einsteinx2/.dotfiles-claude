## Skills: keep each SKILL.md short

After a compaction of the conversation, Claude Code keeps only the first 5,000 tokens of a skill, and
25,000 for all skills together. A longer skill then loses its last steps, with no message.

When you write or change a skill, in any repository:

- Aim for a `SKILL.md` of less than 10,000 characters. Do not go over 18,000. Check with `wc -m`.
- Keep in it: the steps in their order, the safety rules, and when to read each side file.
- Move to a side file in the folder of the skill what only one step needs: a long table, a template,
  the prompt of an agent, a rare case. Name it as `${CLAUDE_SKILL_DIR}/<file>.md`.
- If a run is long or reads side files, say near the top: "After a compaction, read this file and the
  side file of the current step again."
- Only the user permits a longer skill. Then add the line `# size-limit: <characters> <reason>` to its
  frontmatter.
- For a skill that is already too long, name `/cleanup-skills`.
