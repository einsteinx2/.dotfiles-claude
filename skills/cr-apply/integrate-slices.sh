#!/usr/bin/env bash
# Integrate the commits of cr-apply slice branches into the current branch.
#
# Usage: integrate-slices.sh <rewrite-base> <slice-base> <slice-branch>...
#
# The folds do not change <rewrite-base> or a commit before it: a fixup folds only into a commit
# after it, and only if exactly one commit after it has the target subject. A fixup can name its
# target with one trailer `Fixup-Target: <full sha>`; if that commit is <rewrite-base> or older,
# the fixup does not fold, also when a later commit has the same subject. A fixup that does not
# fold stays on top as a normal commit. It keeps the trailer only if the caller must fold it by
# hand: an ambiguous, unclear, or dropped target, or a fold conflict. <slice-base> is the commit
# that the slice branches started from. The script cherry-picks each commit of
# <slice-base>..<slice-branch> in order. It folds each `fixup!` commit at once, so a fold
# conflict always involves the top commit. If a fold conflicts, the script keeps the fix as a
# normal commit on top of the branch. The folds never move another branch, also with the
# setting rebase.updateRefs of the user.
#
# Output: one line per slice commit: `folded`, `on-top`, `on-top(<reason>)`, or
# `dropped(<reason>)`, then `: <name of the fix>` (see fix_name). A `folded` line ends with
# `(into: <subject of the target commit>)`.
# Exit 1: a cherry-pick failed. The commits before the failed commit stay integrated, and the
# last line is `FAILED cherry-pick: <branch> <commit> <subject>`.
# Exit 2: too few arguments, or the branch has a `fixup!`, `amend!`, or `squash!` commit after
# <rewrite-base> at the start.
set -euo pipefail

if [[ $# -lt 3 ]]; then
  echo "usage: $0 <rewrite-base> <slice-base> <slice-branch>..." >&2
  exit 2
fi

rewrite_base=$1
slice_base=$2
shift 2

# The autosquash of each fold would also move such a commit, and maybe into the wrong commit.
if [[ $(git log --format=%s "$rewrite_base..HEAD" | grep -cE '^(fixup|amend|squash)!' || true) != 0 ]]; then
  echo "the branch has a fixup!, amend!, or squash! commit after $rewrite_base: fold it or reword it first" >&2
  exit 2
fi

# Turn the `fixup!` commit at HEAD into a normal commit. The body of the fixup is the message.
# Without `keep`, the message loses the Fixup-Target trailer of its last paragraph.
keep_on_top() { # subject [keep]
  local subject=$1 body para head=""
  body=$(git log -1 --format=%b)
  if [[ ${2:-} != keep ]]; then
    para=${body##*$'\n\n'}
    [[ $para == "$body" ]] || head=${body%"$para"}
    body=$head$(grep -vE '^Fixup-Target: [0-9a-f]+$' <<<"$para" || true)
  fi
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

dropped=" "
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
          dropped+="$commit "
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

    # The separator setting of the user changes which lines git reads as trailers.
    target=$(git -c trailer.separators=: log -1 --format='%(trailers:key=Fixup-Target,valueonly)')
    if [[ -n $target ]] && { [[ ! $target =~ ^[0-9a-f]{40}([0-9a-f]{24})?$ ]] ||
      ! git cat-file -e "$target^{commit}" 2>/dev/null; }; then
      keep_on_top "$subject" keep
      echo "on-top(unclear fold target): $fix"
      continue
    fi
    # The change of a dropped commit is in another commit: a fold by subject can pick a wrong one.
    if [[ -n $target && $dropped == *" $target "* ]]; then
      keep_on_top "$subject" keep
      echo "on-top(dropped target): $fix"
      continue
    fi
    # A pushed commit keeps its SHA, so a named target at or before the rewrite base is pushed.
    if [[ -n $target ]] && git merge-base --is-ancestor "$target" "$rewrite_base" 2>/dev/null; then
      keep_on_top "$subject"
      echo "on-top(pushed target): $fix"
      continue
    fi

    # Autosquash also matches a prefix of a subject. Fold only into one exact match after the
    # rewrite base, so that a fix of a pushed commit never lands in a commit with a similar subject.
    targets=$(git log --format=%s "$rewrite_base..HEAD~1" | grep -cFx -- "${subject#fixup! }" || true)
    if [[ $targets == 0 ]]; then
      keep_on_top "$subject"
      echo "on-top(no fold target): $fix"
      continue
    elif [[ $targets != 1 ]]; then
      keep_on_top "$subject" keep
      echo "on-top(ambiguous fold target): $fix"
      continue
    fi

    picked=$(git rev-parse HEAD)
    if GIT_SEQUENCE_EDITOR=: git -c rebase.updateRefs=false rebase -i --autosquash "$rewrite_base" \
      >/dev/null 2>&1 </dev/null; then
      # The rebase keeps each unchanged commit, so HEAD stays the picked fixup if it did not fold.
      # An older fixup of the branch can be at HEAD after a fold: do not test the subject.
      if [[ $(git rev-parse HEAD) == "$picked" ]]; then
        keep_on_top "$subject"
        echo "on-top(no fold target): $fix"
      else
        echo "folded: $fix (into: ${subject#fixup! })"
      fi
    else
      git rebase --abort
      keep_on_top "$subject" keep
      echo "on-top(fold conflict): $fix"
    fi
  done < <(git rev-list --reverse "$slice_base..$branch")
done
