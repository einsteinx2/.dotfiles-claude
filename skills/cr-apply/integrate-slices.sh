#!/usr/bin/env bash
# Integrate the commits of cr-apply slice branches into the current branch.
#
# Usage: integrate-slices.sh <merge-base> <slice-base> <slice-branch>...
#
# <slice-base> is the commit that the slice branches started from. The script cherry-picks each
# commit of <slice-base>..<slice-branch> in order. It folds each `fixup!` commit at once,
# so a fold conflict always involves the top commit. If a fold conflicts, the script keeps the
# fix as a normal commit on top of the branch.
#
# Output: one line per slice commit: `folded`, `on-top`, `on-top(<reason>)`, or
# `dropped(<reason>)`, then `: <name of the fix>` (see fix_name). A `folded` line ends with
# `(into: <subject of the target commit>)`.
# Exit 1: a cherry-pick failed. The commits before the failed commit stay integrated, and the
# last line is `FAILED cherry-pick: <branch> <commit> <subject>`.
set -euo pipefail

if [[ $# -lt 3 ]]; then
  echo "usage: $0 <merge-base> <slice-base> <slice-branch>..." >&2
  exit 2
fi

merge_base=$1
slice_base=$2
shift 2

# Turn the `fixup!` commit at HEAD into a normal commit. The body of the fixup is the message.
keep_on_top() {
  local subject=$1 body
  body=$(git log -1 --format=%b)
  git commit --amend --quiet -m "${body:-${subject#fixup! }}"
}

# Print the name of the fix in a slice commit. For a `fixup!` commit, this is the first line of
# its body: the message of the agent. Without a body, and for a normal commit, it is the subject
# without the `fixup! ` prefix.
fix_name() {
  local commit=$1 subject=$2 body=""
  if [[ $subject == fixup!* ]]; then
    body=$(git log -1 --format=%b "$commit")
    body=${body%%$'\n'*}
  fi
  echo "${body:-${subject#fixup! }}"
}

for branch in "$@"; do
  while read -r commit; do
    subject=$(git log -1 --format=%s "$commit")
    fix=$(fix_name "$commit" "$subject")

    if ! git cherry-pick "$commit" >/dev/null 2>&1; then
      # The branch already holds this change (for example from a fix of a batch check): the
      # cherry-pick stops with an empty result and no conflict. Drop the commit.
      if git rev-parse -q --verify CHERRY_PICK_HEAD >/dev/null &&
        [[ -z $(git ls-files --unmerged) ]] && git diff --quiet HEAD; then
        if git cherry-pick --skip >/dev/null 2>&1; then
          echo "dropped(already on the branch): $fix"
          continue
        fi
      fi
      git cherry-pick --abort >/dev/null 2>&1 || true
      echo "FAILED cherry-pick: $branch $commit $subject"
      exit 1
    fi

    if [[ $subject != fixup!* ]]; then
      echo "on-top: $subject"
      continue
    fi

    if GIT_SEQUENCE_EDITOR=: git rebase -i --autosquash "$merge_base" >/dev/null 2>&1 </dev/null; then
      # The fixup stays at HEAD if its target is not in the range.
      if [[ $(git log -1 --format=%s) == fixup!* ]]; then
        keep_on_top "$subject"
        echo "on-top(no fold target): $fix"
      else
        echo "folded: $fix (into: ${subject#fixup! })"
      fi
    else
      git rebase --abort
      keep_on_top "$subject"
      echo "on-top(fold conflict): $fix"
    fi
  done < <(git rev-list --reverse "$slice_base..$branch")
done
