## Bash tool: run programs, do not edit or read files

A permission check reads the text of each Bash command before the command runs. It approves a
short command that runs one known program on literal paths. It cannot approve a long command, a
script inside a command, or a path in a shell variable, so each of those stops the work with a
prompt. Write each Bash command so that the check can approve it.

**Change a file with the Edit and Write tools only.**

- Never change a file with `python3 - <<EOF`, `python3 -c`, `node -e`, `sed -i`, `perl -pi`,
  `awk`, `cat > file <<EOF`, `echo >`, `printf >`, or `tee`.
- A script that reads a file, checks that the old text occurs one time, and writes the new text
  does what Edit does. Edit refuses an old text that is absent or not unique.
- For the same replacement in many files, find the files first. Then call Edit with
  `replace_all` for each file. Send the Edit calls of one step in one message.
- For a new file, call Write. This applies to a test file, a JSON file, and a temporary script
  too.
- For a JSON or YAML file, call Read and then Edit. Do not write the file with `jq`, `yq`, or a
  script.

**A file outside the working directory of the session needs a Read before the first Edit.**
Examples are a file in a git worktree at another path and a file in another repository.

- Call Read on the part of the file that you change. Then call Edit.
- If Edit answers that the file was not read or that it changed, call Read again. Then repeat
  the Edit.
- Do not use a script to skip the Read. A new file needs no Read: call Write.

**Read a file with the Read tool.**

- Never read a file with `cat`, `head`, `tail`, `sed -n`, or `awk` in Bash. Call Read with
  `offset` and `limit` for a part of a large file.
- To search, run one plain `grep` or `find` command on literal absolute paths, with no other
  program in the command. On macOS, Linux, and WSL, this is the usual form: Claude Code leaves
  the Grep and Glob tools out by default there. Do not look for them with a tool search.
- If your tool list has the Grep and Glob tools, as on Windows, use them and not the commands.
- `2>&1`, `| head -N`, and `| tail -N` after a program that you run are permitted: they only
  trim its output.

**Write each path as a literal absolute path.**

- Never put a path in a shell variable (`W=/path/to/worktree; ... $W/file`). Repeat the full
  path in each command.
- Never use `cd`. Use the directory flag of the program: `git -C <dir>`, `go -C <dir>`,
  `npm --prefix <dir>`, `make -C <dir>`.

**Run one program in each Bash call.**

- Do not chain programs with `&&`, `;`, or a newline. Send independent calls in one message, so
  that they run in parallel. Send dependent calls one after the other.
- Do not use a `for` or `while` loop, `bash -c`, `sh -c`, or command substitution where separate
  calls do the work.
- Do not write a script in the command to inspect or compute something that Read and a search
  can answer.
- If the work needs a real script, call Write to put the script in the scratchpad or the
  temporary directory of the session. Then run the script by its absolute path, with the paths
  that it works on as arguments.

These forms stay permitted, because a program reads the text on standard input: a quoted heredoc
for `git commit -F -`, `gh pr create --body-file -`, and `gh issue create --body-file -`, and
`git commit -m "$(cat <<'EOF' ... EOF)"`.

### Subagents

A subagent follows the same rules. When you write the prompt of an Agent call whose work can
change files or run commands, add this block to the prompt, verbatim:

```
Tool rules (must obey):
- Change a file with the Edit and Write tools only. Never use a Python or Node script,
  `sed -i`, `perl -pi`, a heredoc (`cat > file <<EOF`), `echo >`, or `printf >` for that.
- A file outside your working directory needs a Read before the first Edit: Read the part
  that you change, then Edit. Never use a script to skip the Read.
- Read a file with the Read tool, never with `cat`, `head`, `tail`, or `sed -n`. Search with
  one plain `grep` or `find` command. Use the Grep and Glob tools only if your tool list has
  them; most macOS and Linux sessions do not.
- Write each path as a literal absolute path. Never put a path in a shell variable and never
  use `cd`: use `git -C <dir>`, `go -C <dir>`, `npm --prefix <dir>`.
- Run one program in each Bash call. No `&&` or `;` chains, no loops, no `bash -c`. Send
  independent calls in one message.
- If the work needs a real script, create it with Write in the temporary directory and run it
  by its absolute path.
```
