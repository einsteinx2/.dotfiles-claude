#!/usr/bin/env bash
# Run a Codex review of a git branch or of a component, with a Codex skill of this repo, and write
# its report.
#
# Usage: codex-review.sh [--skill cr-deep|cr] [--fix] [--model <model>] [--effort <level>]
#                        [--base <ref> | --diff <ref>] [--head <ref>] [--commits-only]
#                        [--scope <text>] [<dir>]
#        codex-review.sh --component <name> --files <pathspec> [--files <pathspec>]...
#                        [--findings-dir <dir>] [--model <model>] [--effort <level>]
#                        [--scope <text>] [<dir>]
#
# Codex runs its own skill (codex/skills/<skill> of this repo), which must be linked into
# ~/.agents/skills or $CODEX_HOME/skills. The skill cr-deep (the default) gives a report file
# `code-review-<branch>-<date>-<id>-codex.md` at the repo root, which /cr-apply reads. The skill cr
# gives the handoff report of one reviewer, in a file in the temp directory.
# --fix (only with --skill cr) lets Codex apply and commit the fixes. It needs
# CR_DEEP_CODEX_SANDBOX=danger-full-access: the other sandboxes keep .git read-only.
# <dir> is a directory in the repository to review. The default is the current directory.
# The review covers <base>..HEAD and the uncommitted changes. The default base is the base of the
# open pull request of the branch (if gh finds one), else the default branch of origin, else
# origin/main, origin/master, main, or master.
# A base such as HEAD~3 in a history of 3 commits covers the whole history.
# --commits-only leaves the uncommitted changes out of the review, for a scope that names commits.
# --head <ref> ends the review at an older commit in place of HEAD. It implies --commits-only.
# --diff <ref> reviews `git diff <ref> HEAD`, also if <ref> is no ancestor of HEAD, for example
# after an amend. It implies --commits-only.
# --component <name> (only with --skill cr-deep) reviews existing code in place of a change: each
# tracked file that a --files matches, as it is in the checkout. --files takes a git pathspec from
# the repo root, also ':(exclude,glob)**/*_test.go'. Each one, except an exclude, must match a file.
# --findings-dir <dir> (only with --component) makes each review agent write each finding to a file
# in <dir> at once, so a run that stops at the usage limit keeps them. <dir> must not exist yet, and
# must be outside the repository. It needs CR_DEEP_CODEX_SANDBOX=danger-full-access: the other sandboxes
# cannot write there.
# The Codex profile `review` ($CODEX_HOME/review.config.toml) sets the default effort.
# The sandbox is read-only. The environment variable CR_DEEP_CODEX_SANDBOX sets another mode of
# `codex --sandbox`, for example on a VM.
#
# Output at the start: `log:` and `watch:` (a `tail -f` command for the log), then `session:` if
# Codex names its session in 2 minutes. At the end: the lines `report:`, `log:`, `session:`,
# `model:`, `effort:`, and `resume:`, and a line `warning:` if Codex moved HEAD, switched the
# branch, or changed the working tree, or if the script could not compare the working tree. With
# --fix, Codex commits on the branch: the warning comes only if the branch changed or HEAD is
# detached, for example after a failed rebase.
# Exit 1: Codex failed or wrote no valid report. The log file holds the transcript. The error output
# names the findings directory, and holds the `resume:` line if Codex named its session.
# Exit 2: bad arguments, no codex, no Codex skill, no git repository, no base, a pull request
# base that is not fetched, a failed search for the pull request (for example no network or no
# login of gh), or staged changes in a --fix run that leaves them out of the review.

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
diff_ref=""
head_ref=HEAD
commits_only=""
scope=""
component=""
files=()
findings_dir=""
dir="."

while [[ $# -gt 0 ]]; do
  case $1 in
    --fix)
      fix=1
      shift
      ;;
    --commits-only)
      commits_only=1
      shift
      ;;
    --skill | --model | --effort | --base | --diff | --head | --scope | --component | --files | --findings-dir)
      if [[ $# -lt 2 || -z $2 ]]; then
        echo "$1 needs a value" >&2
        exit 2
      fi
      case $1 in
        --skill) skill=$2 ;;
        --model) model=$2 ;;
        --effort) effort=$2 ;;
        --base) base_ref=$2 ;;
        --diff)
          diff_ref=$2
          commits_only=1
          ;;
        --head)
          head_ref=$2
          commits_only=1
          ;;
        --scope) scope=$2 ;;
        --component) component=$2 ;;
        --files) files+=("$2") ;;
        --findings-dir) findings_dir=$2 ;;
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
if [[ -n $diff_ref ]]; then
  if [[ -n $base_ref ]]; then
    echo "use --base or --diff, not both" >&2
    exit 2
  fi
  base_ref=$diff_ref
fi
sandbox=${CR_DEEP_CODEX_SANDBOX:-read-only}
if [[ -n $component || ${#files[@]} -gt 0 || -n $findings_dir ]]; then
  if [[ -z $component || ${#files[@]} -eq 0 ]]; then
    echo "a component review needs --component and --files" >&2
    exit 2
  fi
  if [[ $skill != cr-deep || -n $base_ref || $head_ref != HEAD || -n $commits_only ]]; then
    echo "--component reviews the files of the checkout with cr-deep: use no --base, --diff, --head, --commits-only, or --skill cr" >&2
    exit 2
  fi
fi
if [[ -n $findings_dir ]]; then
  if [[ $sandbox != danger-full-access ]]; then
    echo "--findings-dir needs CR_DEEP_CODEX_SANDBOX=danger-full-access: the sandbox $sandbox cannot write there" >&2
    exit 2
  fi
fi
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
checkout_sha=$(git -C "$root" rev-parse HEAD)
if ! head_sha=$(git -C "$root" rev-parse --verify --quiet "$head_ref^{commit}"); then
  echo "not a commit: $head_ref" >&2
  exit 2
fi
# The option overrides a diff.ignoreSubmodules in the git config, which hides a staged submodule.
if [[ -n $fix && -n $commits_only ]] && ! git -C "$root" diff --cached --quiet --ignore-submodules=none; then
  echo "the staged changes are not in the scope, and a commit of --fix can take them: commit or unstage them first" >&2
  exit 2
fi

# True for the parent of a root commit, for example HEAD~3 in a history of 3 commits. In a shallow
# clone, the history only seems to end there.
is_before_root() { # ref
  local sha
  [[ $1 =~ ^(.+)~([0-9]+)$ ]] || return 1
  [[ $(git -C "$root" rev-parse --is-shallow-repository) == false ]] || return 1
  # rev-list also takes a range or an option such as --all. rev-parse --verify takes one commit only.
  sha=$(git -C "$root" rev-parse --verify --quiet "${BASH_REMATCH[1]}^{commit}" 2>/dev/null) || return 1
  [[ $(git -C "$root" rev-list --count --first-parent "$sha") == "${BASH_REMATCH[2]}" ]]
}

before_root=""
if [[ -n $component ]]; then
  # No change, so no base. The checks below then find no commit.
  base_ref=$head_sha
elif [[ -z $base_ref ]]; then
  # The upstream of the branch is no base: after a push, the branch has no commits ahead of it.
  # A detached HEAD has no pull request.
  pr_base=""
  if [[ $branch != HEAD ]] && command -v gh >/dev/null 2>&1; then
    gh_log=$(mktemp "${TMPDIR:-/tmp}/codex-review-gh.XXXXXX")
    gh_status=0
    pr_base=$(cd "$root" && gh pr view --json baseRefName,state \
      --jq 'select(.state == "OPEN") | .baseRefName' 2>|"$gh_log" </dev/null) || gh_status=$?
    gh_error=$(<"$gh_log")
    rm -f "$gh_log"
    if [[ $gh_status -ne 0 ]]; then
      # gh has no exit code of its own for "no pull request", so only the message tells.
      case $gh_error in
        # A GH_HOST that matches no remote gives "none of the git remotes ... correspond to": that is
        # an error of the setup, not a repository on another host.
        *"pull requests found"* | *"no git remotes found"* | *"none of the git remotes"*"point to a known GitHub host"*) pr_base="" ;;
        *)
          echo "cannot find out if the branch has a pull request, so the base is not known: pass --base <ref>. gh pr view failed (exit $gh_status):
$gh_error" >&2
          exit 2
          ;;
      esac
    fi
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
  if ! is_before_root "$base_ref"; then
    echo "not a commit: $base_ref" >&2
    exit 2
  fi
  before_root=1
fi
if [[ -n $before_root ]]; then
  # The empty tree: a diff against it holds each file of the root commit.
  base_sha=$(git -C "$root" hash-object -t tree /dev/null)
  range=$head_sha
elif [[ -n $diff_ref ]]; then
  # No merge base: an amend of the root commit leaves no common commit.
  base_sha=$(git -C "$root" rev-parse "$diff_ref^{commit}")
  range=$base_sha..$head_sha
elif base_sha=$(git -C "$root" merge-base "$head_sha" "$base_ref"); then
  range=$base_sha..$head_sha
else
  echo "$head_ref and $base_ref have no common commit: pass another --base" >&2
  exit 2
fi

commits=$(git -C "$root" log --format='%h %s' "$range")
# The option overrides a status.showUntrackedFiles=no in the git config.
changes=$(git -C "$root" status --porcelain --untracked-files=normal -- . ':(exclude)code-review-*.md')
if [[ -n $diff_ref ]]; then
  # The branch can have no commit of its own and still differ, for example after a removed commit.
  if git -C "$root" diff --quiet --ignore-submodules=none "$base_sha" "$head_sha"; then
    echo "nothing to review: no difference between $diff_ref and $head_ref"
    exit 0
  fi
elif [[ -z $commits && -n $commits_only ]]; then
  echo "nothing to review: no commits in $base_ref..$head_ref"
  exit 0
elif [[ -z $component && -z $commits && -z $changes ]]; then
  echo "nothing to review: no commits in $base_ref..HEAD and no uncommitted changes"
  exit 0
fi

component_files=()
if [[ -n $component ]]; then
  # Without --error-unmatch, a mistyped path only makes the component smaller, with no message.
  if ! git -C "$root" ls-files --error-unmatch -- "${files[@]}" >/dev/null; then
    echo "each --files must match a tracked file: see the message of git above" >&2
    exit 2
  fi
  # -z gives each name as it is. The index also names a file that is deleted or not checked out.
  while IFS= read -r -d '' path; do
    if [[ -f $root/$path ]]; then
      component_files+=("$path")
    else
      echo "note: no file in the checkout, so not part of the review: $path" >&2
    fi
  done < <(git -C "$root" ls-files -z -- "${files[@]}")
  if [[ ${#component_files[@]} -eq 0 ]]; then
    echo "no tracked file matches --files in the checkout" >&2
    exit 2
  fi
fi
if [[ -n $findings_dir ]]; then
  # In the repository, the findings look like a change that Codex made to the checkout. -ef also
  # knows a folder by another case of its name.
  parent=$findings_dir
  while [[ ! -d $parent ]]; do parent=$(dirname "$parent"); done
  parent=$(cd "$parent" && pwd -P)
  while [[ $parent != / && ! $parent -ef $root ]]; do parent=$(dirname "$parent"); done
  if [[ $parent -ef $root ]]; then
    echo "the findings directory must be outside the repository: $findings_dir" >&2
    exit 2
  fi
  # Only one run can make the directory, so two runs never share one.
  if ! mkdir -p "$(dirname "$findings_dir")" || ! mkdir "$findings_dir"; then
    echo "cannot make the findings directory, which must not exist yet: $findings_dir" >&2
    exit 2
  fi
  findings_dir=$(cd "$findings_dir" && pwd -P)
fi

# A file name has at most 255 bytes, and the names below add about 60. In ASCII, each character is a byte.
safe_branch=$(printf '%s' "$branch${component:+-$component}" | LC_ALL=C tr -cs 'A-Za-z0-9._' '-')
safe_branch=${safe_branch:0:150}
safe_branch=${safe_branch%-}
stamp=$(date +%Y-%m-%d-%H%M)
# Codex runs in the repository, so a relative path would name another folder there.
tmp_dir=$(cd "${TMPDIR:-/tmp}" && pwd)
# mktemp gives each run its own log, also for two repositories with the same branch name. Its suffix
# makes the name of the report unique too.
log=$(mktemp "$tmp_dir/codex-review-$safe_branch-$stamp.XXXXXX")
if [[ $skill == cr ]]; then
  # Not at the repo root: /cr-apply picks the newest code-review-*.md file there.
  report="$tmp_dir/codex-cr-$safe_branch-$stamp.${log##*.}"
else
  report="$root/code-review-$safe_branch-$stamp-${log##*.}-codex.md"
fi
# Codex writes this file from its start on. Only a complete and valid report goes to $report.
message=$log-report.md
(umask 077 && : >|"$message")
prompt=$(mktemp "$tmp_dir/codex-review-prompt.XXXXXX")
codex_pid=""
# A stopped script stops its Codex run too.
trap 'rm -f "$prompt"; if [[ -n $codex_pid ]]; then kill "$codex_pid" 2>/dev/null || true; fi; [[ -s $message ]] || rm -f "$message"' EXIT

# The skill holds the review instructions. The prompt gives only the arguments and the scope.
{
  printf '$%s --report-in-message%s\n\n' "$skill" "${fix:+ --fix}"
  printf 'Scope of this run:\n\n'
  printf -- '- Repository root: `%s`\n' "$root"
  printf -- '- Branch: `%s`\n' "$branch"
  if [[ -n $component ]]; then
    printf '%s\n' "${component_files[@]}" >|"$log-files.txt"
    printf -- '- Component to review: %s. Review its code as it is now in the checkout, at commit `%s`. It is not a change: there is no diff and no base.\n' "$component" "$head_sha"
    printf -- '- Files of the component: %s files. The file `%s` lists them, one path on each line.\n' "${#component_files[@]}" "$log-files.txt"
    if [[ -n $findings_dir ]]; then
      printf -- '- Findings directory: `%s`\n' "$findings_dir"
    fi
  else
    printf -- '- Base: `%s` (`%s`)\n' "$base_ref" "$base_sha"
  fi
  if [[ -n $diff_ref ]]; then
    printf -- '- Diff to review: `git diff %s %s`. Review only this diff. The commits below can hold more.\n' "$base_sha" "$head_sha"
  fi
  if [[ -n $commits ]]; then
    printf -- '- Commits to review (`git log %s`):\n' "$range"
    while IFS= read -r line; do
      printf -- '  - `%s` %s\n' "${line%% *}" "${line#* }"
    done <<<"$commits"
  elif [[ -z $component ]]; then
    printf -- '- Commits to review: none\n'
  fi
  if [[ $head_sha != "$checkout_sha" ]]; then
    printf -- '- The review ends at `%s`, not at `HEAD`. If `HEAD` no longer has the problem of a finding, say so in the finding.\n' "$head_sha"
  fi
  if [[ -n $commits_only ]]; then
    printf -- '- Uncommitted changes are not part of this review. Report no finding about them.\n'
    if [[ -n $changes || $head_sha != "$checkout_sha" ]]; then
      # The files of the checkout can differ from the reviewed commit.
      printf -- '- Read the reviewed version of a file with `git show %s:<path>`, not from the checkout. For a file that the reviewed changes delete or rename, read the old version with `git show %s:<path>`. A path that neither commit holds is not part of the review. For a staged rename, use the old path.\n' "$head_sha" "$base_sha"
    fi
    if [[ -n $changes ]]; then
      printf -- '- Changes in the checkout to leave out (`git status --porcelain`):\n'
      while IFS= read -r line; do
        printf -- '  - `%s`\n' "$line"
      done <<<"$changes"
    fi
  elif [[ -n $changes ]]; then
    if [[ -n $component ]]; then
      printf -- '- The checkout has uncommitted changes. Review the files of the component with them. A changed file that is not in the list of the component is not part of this review (`git status --porcelain`):\n'
    else
      printf -- '- Uncommitted changes (`git status --porcelain`):\n'
    fi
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
args=(--strict-config exec --color never -C "$root" -o "$message" -c 'approval_policy="never"')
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
# `git status` shows a new folder as one line, and an untracked file with no sign of a change. The
# state is the name, the executable bit, and the content of each file, the target of each link, and
# the full state of each nested repository. Fails at a file that it cannot read.
untracked_state() ( # dir, pathspecs
  cd -- "$1" || exit 1
  dir=$1
  shift
  # For a folder that it cannot open, git only prints a warning.
  [[ -z $(git ls-files --others --exclude-standard 2>&1 >/dev/null) ]] || exit 1
  git ls-files -z --others --exclude-standard -- "$@" | {
    files=()
    while IFS= read -r -d '' path; do
      if [[ -L $path ]]; then
        target=$(readlink "./$path") || exit 1
        printf '%q -> %q\n' "$path" "$target"
      elif [[ $path == */ ]]; then
        printf '%q\n' "$path"
        tree_state "$dir/$path" </dev/null || exit 1
      elif [[ -f $path && -r $path ]]; then
        files+=("$path")
        if [[ -x $path ]]; then printf '%q (executable)\n' "$path"; else printf '%q\n' "$path"; fi
      else
        exit 1
      fi
    done
    # The hashes come in the order of the names above. A filter could hide a change of line ends.
    [[ ${#files[@]} -eq 0 ]] || printf '%s\0' "${files[@]}" | xargs -0 git hash-object --no-filters --
  }
)
# Fails if git cannot read the working tree: two failed states look the same.
tree_state() { # dir
  local head path paths=(.)
  if [[ $1 == "$root" ]]; then paths+=(${new_reports[@]+"${new_reports[@]}"}); fi
  # A nested repository can have no commit yet (status 1): then compare with the empty tree.
  head=$(git -C "$1" rev-parse --verify --quiet HEAD || [[ $? == 1 ]]) || return 1
  [[ -n $head ]] || head=$(git -C "$1" hash-object -t tree /dev/null) || return 1
  echo "$head"
  # The staged version of a file can change while the file and its status stay the same.
  git -C "$1" diff --cached --raw --no-abbrev --ignore-submodules=none "$head" &&
    git -C "$1" diff --binary --no-color --no-ext-diff --no-textconv --ignore-submodules=none "$head" &&
    git -C "$1" status --porcelain -- "${paths[@]}" &&
    untracked_state "$1" "${paths[@]}" || return 1
  # For a submodule with changes, the diff only says that it has some. A link can lead back to this folder.
  git -C "$1" diff --name-only -z --ignore-submodules=none "$head" | while IFS= read -r -d '' path; do
    [[ -L $1/$path || ! -e $1/$path/.git ]] || tree_state "$1/$path" </dev/null || exit 1
  done
}
root_reports() {
  find "$root" -maxdepth 1 -name 'code-review-*-codex.md'
}
new_reports=()
reports_before=$(root_reports)
branch_before=$(branch_state)
head_before=$(head_state)
tree_unknown=""
tree_before=$(tree_state "$root") || tree_unknown=1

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
else
  # Another run can put its report at the repo root meanwhile: Codex did not change that.
  while IFS= read -r path; do
    if ! grep -qxF -- "$path" <<<"$reports_before"; then
      new_reports+=(":(exclude,literal)${path##*/}")
    fi
  done < <(root_reports)
  tree_after=$(tree_state "$root") || tree_unknown=1
  if [[ -z $tree_unknown && $tree_after != "$tree_before" ]]; then
    changed="the working tree changed"
  fi
fi
warning=""
if [[ -n $changed ]]; then
  warning="warning: Codex changed the checkout ($changed). Check git status and git reflog."
elif [[ -z $fix && -n $tree_unknown ]]; then
  warning="warning: the script could not read the full working tree, so it is not known if Codex changed it. Check git status."
fi

used_model=$(first_value 'model: ')
used_effort=$(first_value 'reasoning effort: ')
session=$(first_value 'session id: ')

print_resume() {
  local opts
  printf -v opts '%q ' "${run_args[@]}"
  printf 'resume: codex resume %s-C %q %s\n' "$opts" "$root" "$session"
}

fail() { # message
  echo "$1" >&2
  if [[ -s $message ]]; then
    echo "the final message of Codex: $message" >&2
  fi
  if [[ -n $warning ]]; then
    echo "$warning" >&2
  fi
  if [[ -n $findings_dir ]]; then
    echo "findings up to the stop: $findings_dir" >&2
  fi
  if [[ -n $session ]]; then
    print_resume >&2
  fi
  if [[ -n $fix ]]; then
    echo "with --fix, Codex can have changed the checkout before it failed: check git status and git log" >&2
  fi
  exit 1
}

if [[ $status -ne 0 || ! -s $message ]]; then
  fail "codex failed (exit $status) or wrote no report. Last lines of $log:
$(tail -n 20 "$log")"
fi
# With a findings directory, Codex writes the full report there: a long one does not fit in a message.
result=$message
if [[ -n $findings_dir && -s $findings_dir/report.md ]]; then
  result=$findings_dir/report.md
fi
if [[ $skill == cr ]]; then
  if ! grep -q 'Main session:' "$result"; then
    fail "the report has no 'Main session:' lines; check it and $log"
  fi
else
  # The skill puts these headings in each report, also with no finding. `### Info` is the last one.
  for heading in '## Summary' '## Findings' '### Info'; do
    if ! grep -q "^$heading" "$result"; then
      fail "the report is not complete, it has no '$heading' section: check $result and $log"
    fi
  done
fi

if ! (umask 077 && sed "s|REVIEWER_PLACEHOLDER|Codex ${used_model:-unknown}, effort ${used_effort:-unknown}|" "$result" >|"$report"); then
  rm -f "$report"
  fail "cannot write the report $report"
fi
rm -f "$message"

echo "report: $report"
echo "log: $log"
echo "session: ${session:-unknown}"
echo "model: ${used_model:-unknown}"
echo "effort: ${used_effort:-unknown}"
if [[ -n $session ]]; then
  print_resume
fi
if [[ -n $warning ]]; then
  echo "$warning"
fi
