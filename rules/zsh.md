## Shell: zsh rules for the Bash tool

The Bash tool runs the login shell of the user, or the shell that `CLAUDE_CODE_SHELL` names. If that
shell is zsh, follow the rules below. To check, run `echo "$0"`: the variable can name a shell that
Claude Code does not use. If the shell is bash, ignore this section.

Write commands so they work the first time.

- Follow `bash-tool.md` first: it says when a command belongs in the Bash tool at all.
- Quote every pattern that a program must receive as text: `--include='*.ts'`,
  `-name '*.py'`, `'foo[extra]'`, `'https://host/path?a=1&b=2'`.
- Quote arguments that contain `*`, `?`, `[`, `]`, `^`, `~`, or `#`.
- If a glob can match nothing, use
  `find <dir> -mindepth 1 -maxdepth 1 ! -name '.*' -name '*.log'`. It finds the same names as the glob:
  no hidden file, and not `<dir>` itself. Do not use a glob qualifier such as `*.log(N)`: Claude Code
  turns qualifiers off, and `(N)` is then a part of the pattern, which matches `a.logN`.
- Do not rely on word splitting of an unquoted `$var`. zsh does not split it. Use an array
  or `${=var}`.
- Arrays start at index 1. `shopt` is bash-only. `declare -A` works in zsh, but not in the bash 3.2
  of macOS.
- `read -p` shows a prompt only in bash. In zsh, it reads from a coprocess: use
  `read 'answer?Prompt: '`.
- If a command needs bash semantics, run it as `bash -c '...'` or write a script with
  `#!/usr/bin/env bash`.
- `noclobber` can be on. Then a redirect `cmd > file` to a file that exists fails at once with "file
  exists", and the command never runs. Use `>|` (or a new file name) to overwrite a log or
  output file, especially in background jobs.
