#!/usr/bin/env bash
# Tests of skills/cr-apply/integrate-slices.sh in a temporary git repository. Needs only git.
# Usage: scripts/tests/integrate-slices/run-tests.sh
# INTEGRATE_SLICES=<path> runs the tests on another copy of the script.

# Each check passes the result of its condition as $?, on purpose.
# shellcheck disable=SC2319
set -uo pipefail

tests_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
script=${INTEGRATE_SLICES:-$tests_dir/../../../skills/cr-apply/integrate-slices.sh}
# The tests run the script in the fixture repository: resolve a relative path first.
[[ $script == /* ]] || script=$PWD/$script
base=$(mktemp -d "${TMPDIR:-/tmp}/integrate-slices-tests.XXXXXX") || exit 1
[[ -n $base && -d $base ]] || exit 1
trap 'rm -rf "$base"' EXIT
repo=$base/repo
# Keep the repository of the caller (GIT_DIR, GIT_INDEX_FILE, ...) and the git settings of the
# user out of the tests.
# shellcheck disable=SC2046
unset $(git rev-parse --local-env-vars)
export HOME=$base/home GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
mkdir -p "$repo" "$HOME" || exit 1

fail=0
check() { # name, exit status of the condition
  if [[ $2 == 0 ]]; then echo "PASS $1"; else echo "FAIL $1"; fail=1; fi
}
commit_file() { # file, content, subject
  echo "$2" >|"$repo/$1"
  git -C "$repo" add "$1"
  git -C "$repo" commit -q -m "$3"
}

git -C "$repo" init -q -b work || exit 1
# The setting moves each branch that points into a rebased range.
git -C "$repo" config rebase.updateRefs true
commit_file p.txt pushed pushed
pushed=$(git -C "$repo" rev-parse HEAD)
commit_file a.txt one add-a
commit_file b.txt one add-b
start=$(git -C "$repo" rev-parse HEAD)
git -C "$repo" branch backup

# Slice 1: a fixup of a commit after the rewrite base, a fixup of the rewrite base, a new commit.
git -C "$repo" switch -q -c slice1
echo two >|"$repo/a.txt"
git -C "$repo" commit -q -am "fixup! add-a" -m "Fix a"
echo two >|"$repo/p.txt"
git -C "$repo" commit -q -am "fixup! pushed" -m "Fix p"
commit_file n.txt one add-n
# Slice 2: a change that slice 1 already brings.
git -C "$repo" switch -q -c slice2 "$start"
commit_file n.txt one add-n-again
git -C "$repo" switch -q work

out=$(cd "$repo" && "$script" "$pushed" "$start" slice1 2>&1); rc=$?
check "slice 1 exits 0" $rc
[[ $out == $'folded: Fix a (into: add-a)\non-top(no fold target): Fix p\non-top: add-n' ]]
check "slice 1 prints one line for each commit" $?
[[ $(git -C "$repo" rev-parse backup) == "$start" ]]; check "the backup branch does not move" $?
git -C "$repo" merge-base --is-ancestor "$pushed" work; check "the rewrite base stays" $?
[[ $(git -C "$repo" log --format=%s "$pushed..work" | tr '\n' ' ') == 'add-n Fix p add-b add-a ' ]]
check "the fixup of the rewrite base stays on top as a normal commit" $?
[[ $(git -C "$repo" show work~3:a.txt) == two ]]; check "the fix of a folds into add-a" $?

out=$(cd "$repo" && "$script" "$pushed" "$start" slice2 2>&1); rc=$?
check "slice 2 exits 0" $rc
[[ $out == 'dropped(already on the branch): add-n-again' ]]; check "a change on the branch is dropped" $?

# Slice 3: a fixup of the rewrite base with a prefix match after it, a fold, a fixup with two
# exact matches.
commit_file q.txt one "pushed for tests"
commit_file d.txt one dup
commit_file d.txt two dup
start=$(git -C "$repo" rev-parse HEAD)
git -C "$repo" switch -q -c slice3
echo three >|"$repo/p.txt"
git -C "$repo" commit -q -am "fixup! pushed" -m "Fix p again"
echo two >|"$repo/b.txt"
git -C "$repo" commit -q -am "fixup! add-b" -m "Fix b"
echo three >|"$repo/d.txt"
git -C "$repo" commit -q -am "fixup! dup" -m "Fix dup"
git -C "$repo" switch -q work

out=$(cd "$repo" && "$script" "$pushed" "$start" slice3 2>&1); rc=$?
check "slice 3 exits 0" $rc
[[ $out == $'on-top(no fold target): Fix p again\nfolded: Fix b (into: add-b)\non-top(ambiguous fold target): Fix dup' ]]
check "slice 3 prints one line for each commit" $?
[[ $(git -C "$repo" log --format=%s "$pushed..work" | tr '\n' ' ') == 'Fix dup Fix p again dup dup pushed for tests add-n Fix p add-b add-a ' ]]
check "only the exact target takes a fold" $?
[[ $(git -C "$repo" show --format= --name-only work~4) == q.txt ]]
check "a fixup of the rewrite base does not fold into a commit with a longer subject" $?
[[ $(git -C "$repo" show work~7:b.txt) == two ]]; check "the fix of b folds into add-b" $?

# A fixup that the branch already holds after the rewrite base stops the script.
echo four >|"$repo/p.txt"
git -C "$repo" commit -q -am "fixup! pushed"
before=$(git -C "$repo" rev-parse HEAD)
out=$(cd "$repo" && "$script" "$pushed" "$start" slice3 2>&1); rc=$?
[[ $rc == 2 && $(git -C "$repo" rev-parse HEAD) == "$before" ]]
check "a fixup on the branch exits 2 and changes nothing" $?

out=$("$script" one two 2>&1); rc=$?
[[ $rc == 2 ]]; check "too few arguments exit 2" $?

exit $fail
