#!/usr/bin/env bash
# Run a Codex review of a git branch, with a Codex skill of this repo, and write its report.
#
# Usage: codex-review.sh [--skill cr-deep|cr] [--fix] [--model <model>] [--effort <level>]
#                        [--base <ref>] [--scope <text>] [<dir>]
#
# Codex runs its own skill (codex/skills/<skill> of this repo), which must be linked into
# ~/.agents/skills or $CODEX_HOME/skills. The skill cr-deep (the default) gives a report file
# `code-review-<branch>-<date>-codex.md` at the repo root, which /cr-apply reads. The skill cr
# gives the handoff report of one reviewer, in a file in the temp directory.
# --fix (only with --skill cr) lets Codex apply and commit the fixes. It needs
# CR_DEEP_CODEX_SANDBOX=danger-full-access: the other sandboxes keep .git read-only.
# <dir> is a directory in the repository to review. The default is the current directory.
# The review covers <base>..HEAD and the uncommitted changes. The default base is the base of the
# open pull request of the branch (if gh finds one), else the default branch of origin, else
# origin/main, origin/master, main, or master.
# The Codex profile `review` ($CODEX_HOME/review.config.toml) sets the default effort.
# The sandbox is read-only. The environment variable CR_DEEP_CODEX_SANDBOX sets another mode of
# `codex --sandbox`, for example on a VM.
#
# Output at the start: `log:` and `watch:` (a `tail -f` command for the log), then `session:` if
# Codex names its session in 2 minutes. At the end: the lines `report:`, `log:`, `session:`,
# `model:`, `effort:`, and `resume:`, and a line `warning:` if Codex moved HEAD, switched the
# branch, or changed the working tree. With --fix, Codex commits on the branch: the warning comes
# only if the branch changed or HEAD is detached, for example after a failed rebase.
# Exit 1: Codex failed or wrote no valid report. The log file holds the transcript.
# Exit 2: bad arguments, no codex, no Codex skill, no git repository, no base, or a pull request
# base that is not fetched.

# The backticks in the printf formats are Markdown, not command substitution.
# shellcheck disable=SC2016
set -euo pipefail

# The skills call the script through the link that install.sh makes, for example
# ~/.claude/skills/cr-codex/../../scripts. cd -P resolves the link before `..`, and so gives the
# folder scripts of the clone. The clone also holds the Codex skills.
script_dir=$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
codex_home=${CODEX_HOME:-$HOME/.codex}

skill=cr-deep
fix=""
model=""
effort=""
base_ref=""
scope=""
dir="."

while [[ $# -gt 0 ]]; do
  case $1 in
    --fix)
      fix=1
      shift
      ;;
    --skill | --model | --effort | --base | --scope)
      if [[ $# -lt 2 || -z $2 ]]; then
        echo "$1 needs a value" >&2
        exit 2
      fi
      case $1 in
        --skill) skill=$2 ;;
        --model) model=$2 ;;
        --effort) effort=$2 ;;
        --base) base_ref=$2 ;;
        --scope) scope=$2 ;;
      esac
      shift 2
      ;;
    -h | --help)
      # The header comment, up to the first empty line.
      awk 'NR > 1 && /^$/ { exit } NR > 1' "$0"
      exit 0
      ;;
    -*)
      echo "unknown option: $1" >&2
      exit 2
      ;;
    *)
      dir=$1
      shift
      ;;
  esac
done

case $skill in
  cr-deep | cr) ;;
  *)
    echo "unknown skill: $skill (use cr-deep or cr)" >&2
    exit 2
    ;;
esac
sandbox=${CR_DEEP_CODEX_SANDBOX:-read-only}
if [[ -n $fix && $skill != cr ]]; then
  echo "--fix works only with --skill cr: /cr-apply applies a cr-deep report" >&2
  exit 2
fi
if [[ -n $fix && $sandbox != danger-full-access ]]; then
  echo "--fix needs CR_DEEP_CODEX_SANDBOX=danger-full-access: the sandbox $sandbox keeps .git read-only, so Codex cannot commit" >&2
  exit 2
fi

if ! command -v codex >/dev/null 2>&1; then
  echo "codex not found: install the Codex CLI, then run 'codex login'" >&2
  exit 2
fi
# Without the skill, Codex reads `$<skill>` as plain text and writes no report in the format.
if [[ ! -f $HOME/.agents/skills/$skill/SKILL.md && ! -f $codex_home/skills/$skill/SKILL.md ]]; then
  skill_src=$(cd "$script_dir/.." && pwd)/codex/skills/$skill
  # %q keeps the printed command right for a path with a space.
  printf "the Codex skill %s is not linked: run 'mkdir -p ~/.agents/skills' and 'ln -s %q ~/.agents/skills/%s'\n" \
    "$skill" "$skill_src" "$skill" >&2
  exit 2
fi

if ! root=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null); then
  echo "not a git repository: $dir" >&2
  exit 2
fi
if ! git -C "$root" rev-parse --verify --quiet HEAD >/dev/null; then
  echo "the branch has no commit yet: $root" >&2
  exit 2
fi
branch=$(git -C "$root" rev-parse --abbrev-ref HEAD)

if [[ -z $base_ref ]]; then
  # The upstream of the branch is no base: after a push, the branch has no commits ahead of it.
  pr_base=""
  if command -v gh >/dev/null 2>&1; then
    pr_base=$(cd "$root" && gh pr view --json baseRefName,state \
      --jq 'select(.state == "OPEN") | .baseRefName' 2>/dev/null </dev/null) || pr_base=""
  fi
  refs=(origin/HEAD origin/main origin/master main master)
  if [[ -n $pr_base ]]; then
    refs=("origin/$pr_base" "$pr_base")
  fi
  for ref in "${refs[@]}"; do
    if git -C "$root" rev-parse --verify --quiet "$ref^{commit}" >/dev/null; then
      base_ref=$ref
      break
    fi
  done
  if [[ -z $base_ref && -n $pr_base ]]; then
    # Another base would add the commits of the base branch to the review.
    echo "the pull request base $pr_base is not fetched: run 'git fetch origin $pr_base:refs/remotes/origin/$pr_base', or pass --base <ref>" >&2
    exit 2
  fi
  if [[ -z $base_ref ]]; then
    echo "no base found: pass --base <ref>" >&2
    exit 2
  fi
  if [[ $base_ref == origin/HEAD ]]; then
    base_ref=$(git -C "$root" rev-parse --abbrev-ref origin/HEAD)
  fi
elif ! git -C "$root" rev-parse --verify --quiet "$base_ref^{commit}" >/dev/null; then
  echo "not a commit: $base_ref" >&2
  exit 2
fi
if ! base_sha=$(git -C "$root" merge-base HEAD "$base_ref"); then
  echo "HEAD and $base_ref have no common commit: pass another --base" >&2
  exit 2
fi

commits=$(git -C "$root" log --format='%h %s' "$base_sha..HEAD")
changes=$(git -C "$root" status --porcelain -- . ':(exclude)code-review-*.md')
if [[ -z $commits && -z $changes ]]; then
  echo "nothing to review: no commits in $base_ref..HEAD and no uncommitted changes"
  exit 0
fi

safe_branch=${branch//\//-}
stamp=$(date +%Y-%m-%d-%H%M)
tmp_dir=${TMPDIR:-/tmp}
tmp_dir=${tmp_dir%/}
if [[ $skill == cr ]]; then
  # Not at the repo root: /cr-apply picks the newest code-review-*.md file there.
  report=$(mktemp "$tmp_dir/codex-cr-$safe_branch-$stamp.XXXXXX")
else
  report="$root/code-review-$safe_branch-$stamp-codex.md"
  if [[ -e $report ]]; then
    stamp=$(date +%Y-%m-%d-%H%M%S)
    report="$root/code-review-$safe_branch-$stamp-codex.md"
  fi
fi
report_name=${report##*/}
# mktemp gives each run its own log, also for two repositories with the same branch name.
log=$(mktemp "$tmp_dir/codex-review-$safe_branch-$stamp.XXXXXX")
prompt=$(mktemp "$tmp_dir/codex-review-prompt.XXXXXX")
tmp_report=""
codex_pid=""
# A stopped script stops its Codex run too.
trap 'rm -f "$prompt" ${tmp_report:+"$tmp_report"}; if [[ -n $codex_pid ]]; then kill "$codex_pid" 2>/dev/null || true; fi' EXIT

# The skill holds the review instructions. The prompt gives only the arguments and the scope.
{
  printf '$%s --report-in-message%s\n\n' "$skill" "${fix:+ --fix}"
  printf 'Scope of this run:\n\n'
  printf -- '- Repository root: `%s`\n' "$root"
  printf -- '- Branch: `%s`\n' "$branch"
  printf -- '- Base: `%s` (`%s`)\n' "$base_ref" "$base_sha"
  if [[ -n $commits ]]; then
    printf -- '- Commits to review (`%s..HEAD`):\n' "${base_sha:0:12}"
    while IFS= read -r line; do
      printf -- '  - `%s` %s\n' "${line%% *}" "${line#* }"
    done <<<"$commits"
  else
    printf -- '- Commits to review: none\n'
  fi
  if [[ -n $changes ]]; then
    printf -- '- Uncommitted changes (`git status --porcelain`):\n'
    while IFS= read -r line; do
      printf -- '  - `%s`\n' "$line"
    done <<<"$changes"
  else
    printf -- '- Uncommitted changes: none\n'
  fi
  if [[ -n $scope ]]; then
    printf -- '- Extra scope instructions from the user: %s\n' "$scope"
  fi
} >|"$prompt"

# Nobody can answer an approval request of `codex exec`, so Codex must not ask. The sandbox stays.
args=(--strict-config exec --color never -C "$root" -o "$report" -c 'approval_policy="never"')
# The resume command reuses run_args, so a follow-up keeps the sandbox, model, and effort.
# The option -s wins over the config and the profile. Both can be shared between machines, so they
# do not change the sandbox of a review.
run_args=(-s "$sandbox")
profile=$codex_home/review.config.toml
if [[ -f $profile ]]; then
  run_args=(-p review "${run_args[@]}")
else
  echo "note: $profile not found; Codex uses the effort of its base config" >&2
fi
if [[ -n $model ]]; then
  run_args+=(-m "$model")
fi
if [[ -n $effort ]]; then
  run_args+=(-c "model_reasoning_effort=\"$effort\"")
fi
args+=("${run_args[@]}")

branch_state() {
  git -C "$root" symbolic-ref -q HEAD || true
}
head_state() {
  git -C "$root" rev-parse HEAD
  branch_state
}
tree_state() {
  git -C "$root" diff --binary --no-color --no-ext-diff --no-textconv HEAD
  git -C "$root" status --porcelain -- . ":(exclude)$report_name"
  # The status line of an untracked file stays the same when its content changes.
  git -C "$root" ls-files -z --others --exclude-standard -- . ":(exclude)$report_name" |
    xargs -0 -r git -C "$root" hash-object -- 2>/dev/null || true
}
branch_before=$(branch_state)
head_before=$(head_state)
tree_before=$(tree_state)

# awk stops at the first match. A `sed | head` pipe can die of SIGPIPE under pipefail.
first_value() { # prefix
  awk -v p="$1" 'index($0, p) == 1 { print substr($0, length(p) + 1); exit }' "$log"
}

# The log fills while Codex works, so a person can follow the review live.
echo "log: $log"
printf 'watch: tail -f %q\n' "$log"
codex "${args[@]}" - <"$prompt" >|"$log" 2>&1 &
codex_pid=$!
# Codex names its session in the first lines of the log. Wait up to 2 minutes for it.
for ((i = 0; i < 600; i++)); do
  early_session=$(first_value 'session id: ')
  if [[ -n $early_session ]]; then
    echo "session: $early_session"
    break
  fi
  kill -0 "$codex_pid" 2>/dev/null || break
  sleep 0.2
done
status=0
wait "$codex_pid" || status=$?
codex_pid=""

# CR_DEEP_CODEX_SANDBOX can give Codex write access, for builds and tests. A reviewer must not
# change code, except with --fix. With --fix, Codex amends and adds commits on the branch, but a
# switch of the branch or a detached HEAD (for example after a failed rebase) is still a surprise.
changed=""
if [[ -n $fix ]]; then
  if [[ $(branch_state) != "$branch_before" ]]; then
    changed="the branch changed or HEAD is detached"
  fi
elif [[ $(head_state) != "$head_before" ]]; then
  changed="HEAD moved or the branch changed"
elif [[ $(tree_state) != "$tree_before" ]]; then
  changed="the working tree changed"
fi
warning=""
if [[ -n $changed ]]; then
  warning="warning: Codex changed the checkout ($changed). Check git status and git reflog."
fi

used_model=$(first_value 'model: ')
used_effort=$(first_value 'reasoning effort: ')
session=$(first_value 'session id: ')

# A failed run must not leave a report at the repo root: /cr-apply picks the newest one.
fail() { # message
  echo "$1" >&2
  if [[ -e $report ]]; then
    mv "$report" "$log-report.md"
    echo "the report moved to $log-report.md" >&2
  fi
  if [[ -n $warning ]]; then
    echo "$warning" >&2
  fi
  if [[ -n $fix ]]; then
    echo "with --fix, Codex can have changed the checkout before it failed: check git status and git log" >&2
  fi
  exit 1
}

if [[ $status -ne 0 || ! -s $report ]]; then
  fail "codex failed (exit $status) or wrote no report. Last lines of $log:
$(tail -n 20 "$log")"
fi
if [[ $skill == cr ]]; then
  if ! grep -q 'Main session:' "$report"; then
    fail "the report has no 'Main session:' lines; check the report and $log"
  fi
elif ! grep -q '^## Summary' "$report"; then
  fail "the report has no '## Summary' section; check the report and $log"
fi

tmp_report=$(mktemp "$tmp_dir/codex-review-report.XXXXXX")
sed "s|REVIEWER_PLACEHOLDER|Codex ${used_model:-unknown}, effort ${used_effort:-unknown}|" "$report" >|"$tmp_report"
mv "$tmp_report" "$report"
tmp_report=""

echo "report: $report"
echo "log: $log"
echo "session: ${session:-unknown}"
echo "model: ${used_model:-unknown}"
echo "effort: ${used_effort:-unknown}"
if [[ -n $session ]]; then
  printf -v resume_opts '%q ' "${run_args[@]}"
  printf 'resume: codex resume %s-C %q %s\n' "$resume_opts" "$root" "$session"
fi
if [[ -n $warning ]]; then
  echo "$warning"
fi
