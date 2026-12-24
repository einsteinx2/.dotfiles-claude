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
# `dropped(<reason>)`, then `: <name of the fix>`. For a `fixup!` commit, the name is the first
# line of its body: the message of the agent. Without a body, and for a normal commit, it is the
# subject without the `fixup! ` prefix. A `folded` line ends with
# `(into: <subject of the target commit>)`.
# Exit 1: a cherry-pick or a git command failed. The commits before the failed commit stay
# integrated, and the last line starts with `FAILED`, for example
# `FAILED cherry-pick: <branch> <commit> <subject>`. After `FAILED HEAD lookup`, `FAILED rebase`, or
# `FAILED message change`, the branch also holds the failed commit, maybe still as a `fixup!` commit.
# Exit 2, with no change: too few arguments, an argument that is not a commit or not a branch, a
# failed git lookup, or a `fixup!`, `amend!`, or `squash!` commit after <rewrite-base> at the start.
set -euo pipefail

if [[ $# -lt 3 ]]; then
  echo "usage: $0 <rewrite-base> <slice-base> <slice-branch>..." >&2
  exit 2
fi

rewrite_base=$1
slice_base=$2
shift 2

for ref in "$rewrite_base" "$slice_base"; do
  if ! git rev-parse --verify --quiet "$ref^{commit}" >/dev/null; then
    echo "not a commit: $ref" >&2
    exit 2
  fi
done
# A tag with the name of a missing branch, or an expression such as `branch~1`, is not a branch.
for branch in "$@"; do
  if ! git show-ref --verify --quiet "refs/heads/$branch"; then
    echo "not a branch: $branch" >&2
    exit 2
  fi
done

# The autosquash of each fold would also move such a commit, and maybe into the wrong commit.
if ! subjects=$(git log --format=%s "$rewrite_base..HEAD"); then
  echo "cannot read the commits after $rewrite_base" >&2
  exit 2
fi
# A failed grep prints no count, so it also stops the script.
if [[ $(grep -cE '^(fixup|amend|squash)!' <<<"$subjects") != 0 ]]; then
  echo "the branch has a fixup!, amend!, or squash! commit after $rewrite_base: fold it or reword it first" >&2
  exit 2
fi

# Stop at the current commit of the current slice.
failed() { # what failed
  echo "FAILED $1: $branch $commit $subject"
  exit 1
}

# Turn the current `fixup!` commit at HEAD into a normal commit. The body of the fixup is the
# message. Without `keep`, the message loses the Fixup-Target trailer of its last paragraph.
keep_on_top() { # [keep]
  local message=$body para head=""
  if [[ ${1:-} != keep ]]; then
    para=${body##*$'\n\n'}
    [[ $para == "$body" ]] || head=${body%"$para"}
    # Status 1 is "no other line". Each other status is an error.
    para=$(grep -vE '^Fixup-Target: [0-9a-f]+$' <<<"$para" || [[ $? == 1 ]]) || failed "message change"
    message=$head$para
  fi
  git commit --amend --quiet -m "${message:-${subject#fixup! }}" || failed "message change"
}

dropped=" "
for branch in "$@"; do
  if ! commits=$(git rev-list --reverse "$slice_base..refs/heads/$branch"); then
    echo "FAILED commit list: $branch"
    exit 1
  fi
  for commit in $commits; do
    # Read all that the fold needs before the cherry-pick: a failure here leaves no `fixup!` commit.
    subject="" body="" target="" pushed=1
    subject=$(git log -1 --format=%s "$commit") || failed "commit lookup"
    fix=$subject
    if [[ $subject == fixup!* ]]; then
      body=$(git log -1 --format=%b "$commit") || failed "commit lookup"
      fix=${body%%$'\n'*}
      fix=${fix:-${subject#fixup! }}
      # The separator setting of the user changes which lines git reads as trailers.
      target=$(git -c trailer.separators=: log -1 --format='%(trailers:key=Fixup-Target,valueonly)' "$commit") ||
        failed "commit lookup"
      if [[ -n $target ]]; then
        # For a missing object, git prints "missing" and succeeds.
        type=$(git cat-file --batch-check='%(objecttype)' <<<"$target") || failed "target lookup"
        [[ $target =~ ^[0-9a-f]{40}([0-9a-f]{24})?$ && $type == commit ]] || target=unclear
      fi
      if [[ -n $target && $target != unclear ]]; then
        # Status 1 is "no". Each other status is an error.
        pushed=0
        git merge-base --is-ancestor "$target" "$rewrite_base" || pushed=$?
        [[ $pushed -le 1 ]] || failed "target lookup"
      fi
      subjects=$(git log --format=%s "$rewrite_base..HEAD") || failed "target lookup"
    fi

    if ! git cherry-pick "$commit" >/dev/null 2>&1; then
      # The branch already holds this change (for example from a fix of a batch check): the
      # cherry-pick stops with an empty result and no conflict. Drop the commit.
      if git rev-parse -q --verify CHERRY_PICK_HEAD >/dev/null &&
        unmerged=$(git ls-files --unmerged) && [[ -z $unmerged ]] && git diff --quiet HEAD; then
        if git cherry-pick --skip >/dev/null 2>&1; then
          dropped+="$commit "
          echo "dropped(already on the branch): $fix"
          continue
        fi
      fi
      git cherry-pick --abort >/dev/null 2>&1 || true
      failed cherry-pick
    fi

    if [[ $subject != fixup!* ]]; then
      echo "on-top: $subject"
      continue
    fi

    if [[ $target == unclear ]]; then
      keep_on_top keep
      echo "on-top(unclear fold target): $fix"
      continue
    fi
    # The change of a dropped commit is in another commit: a fold by subject can pick a wrong one.
    if [[ -n $target && $dropped == *" $target "* ]]; then
      keep_on_top keep
      echo "on-top(dropped target): $fix"
      continue
    fi
    # A pushed commit keeps its SHA, so a named target at or before the rewrite base is pushed.
    if [[ $pushed == 0 ]]; then
      keep_on_top
      echo "on-top(pushed target): $fix"
      continue
    fi

    # Autosquash also matches a prefix of a subject. Fold only into one exact match after the
    # rewrite base, so that a fix of a pushed commit never lands in a commit with a similar subject.
    targets=$(grep -cFx -- "${subject#fixup! }" <<<"$subjects" || true)
    if [[ $targets == 0 ]]; then
      keep_on_top
      echo "on-top(no fold target): $fix"
      continue
    elif [[ $targets != 1 ]]; then
      keep_on_top keep
      echo "on-top(ambiguous fold target): $fix"
      continue
    fi

    picked=$(git rev-parse HEAD) || failed "HEAD lookup"
    if log=$(GIT_SEQUENCE_EDITOR=: git -c rebase.updateRefs=false rebase -i --autosquash "$rewrite_base" \
      2>&1 </dev/null); then
      # The rebase keeps each unchanged commit, so HEAD stays the picked fixup if it did not fold.
      # An older fixup of the branch can be at HEAD after a fold: do not test the subject.
      folded=$(git rev-parse HEAD) || failed "HEAD lookup"
      if [[ $folded == "$picked" ]]; then
        keep_on_top
        echo "on-top(no fold target): $fix"
      else
        echo "folded: $fix (into: ${subject#fixup! })"
      fi
    else
      # With no rebase to abort, the rebase did not start, for example because of a hook.
      if ! git rebase --abort 2>/dev/null; then
        echo "$log" >&2
        failed rebase
      fi
      keep_on_top keep
      echo "on-top(fold conflict): $fix"
    fi
  done
done
