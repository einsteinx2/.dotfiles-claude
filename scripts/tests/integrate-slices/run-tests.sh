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

# Slice 4, in a new repository: a pushed commit and a local commit with the same subject. The
# Fixup-Target trailer tells the two targets apart. The trailer settings of the user change neither
# the trailer that the agent command writes nor the trailer that the script reads.
repo=$base/repo2
mkdir -p "$repo" || exit 1
git -C "$repo" init -q -b work || exit 1
git -C "$repo" config trailer.separators =
git -C "$repo" config trailer.ifMissing doNothing
commit_file s.txt one same
pushed=$(git -C "$repo" rev-parse HEAD)
commit_file l.txt one same
local_same=$(git -C "$repo" rev-parse HEAD)
git -C "$repo" switch -q -c slice4
echo two >|"$repo/s.txt"
git -C "$repo" commit -q -a --fixup="$pushed" -m "Fix s" -m "Fixup-Target: $pushed. Text." \
  -m "Fixup-Target: $pushed"
echo two >|"$repo/l.txt"
git -C "$repo" commit -q -a --fixup="$local_same" -m "Fix l" -m "Fixup-Target: $local_same"
git -C "$repo" switch -q work

out=$(cd "$repo" && "$script" "$pushed" "$local_same" slice4 2>&1); rc=$?
check "slice 4 exits 0" $rc
[[ $out == $'on-top(pushed target): Fix s\nfolded: Fix l (into: same)' ]]
check "slice 4 prints one line for each commit" $?
[[ $(git -C "$repo" show --format= --name-only work~1) == l.txt && $(git -C "$repo" show work~1:s.txt) == one ]]
check "a fixup of a pushed commit does not fold into a local commit with the same subject" $?
[[ $(git -C "$repo" show work~1:l.txt) == two ]]; check "the fix of the local commit folds into it" $?
[[ $(git -C "$repo" log -1 --format=%B work) == "Fix s"$'\n\n'"Fixup-Target: $pushed. Text." ]]
check "the fixup on top keeps its message without the trailer" $?

# Slice 5: a target that the script drops, two targets, and a target with two local commits of
# the same subject. Each of these fixups stays on top with its trailer.
commit_file h.txt one dup2
commit_file h.txt two dup2
h_second=$(git -C "$repo" rev-parse HEAD)
start=$h_second
git -C "$repo" switch -q -c slice5
commit_file f.txt one feat
feat=$(git -C "$repo" rev-parse HEAD)
echo one >|"$repo/t.txt"
git -C "$repo" add t.txt
git -C "$repo" commit -q --fixup="$feat" -m "Test feat" -m "Fixup-Target: $feat"
echo one >|"$repo/u.txt"
git -C "$repo" add u.txt
git -C "$repo" commit -q -m "fixup! feat" -m "Fix u" -m "Fixup-Target: $pushed"$'\n'"Fixup-Target: $feat"
echo one >|"$repo/k.txt"
git -C "$repo" add k.txt
git -C "$repo" commit -q --fixup="$h_second" -m "Fix k" -m "Fixup-Target: $h_second"
git -C "$repo" switch -q work
commit_file f.txt one feat-old
commit_file g.txt one feat

out=$(cd "$repo" && "$script" "$pushed" "$start" slice5 2>&1); rc=$?
check "slice 5 exits 0" $rc
[[ $out == $'dropped(already on the branch): feat\non-top(dropped target): Test feat\non-top(unclear fold target): Fix u\non-top(ambiguous fold target): Fix k' ]]
check "slice 5 prints one line for each commit" $?
[[ $(git -C "$repo" show --format= --name-only work~3) == g.txt ]]
check "a fixup of a dropped commit does not fold into a commit with its subject" $?
[[ $(git -C "$repo" log -1 --format=%B work~2) == "Test feat"$'\n\n'"Fixup-Target: $feat" ]]
check "a fixup of a dropped commit keeps its trailer" $?
[[ $(git -C "$repo" log -1 --format=%B work~1) == "Fix u"$'\n\n'"Fixup-Target: $pushed"$'\n'"Fixup-Target: $feat" ]]
check "a fixup with two targets keeps its trailers" $?
[[ $(git -C "$repo" log -1 --format=%B work) == "Fix k"$'\n\n'"Fixup-Target: $h_second" ]]
check "a fixup with an ambiguous subject keeps its trailer" $?

# An amend! commit on the branch also stops the script.
echo one >|"$repo/z.txt"
git -C "$repo" add z.txt
git -C "$repo" commit -q -m "amend! same" -m "same"
before=$(git -C "$repo" rev-parse HEAD)
out=$(cd "$repo" && "$script" "$pushed" "$start" slice5 2>&1); rc=$?
[[ $rc == 2 && $(git -C "$repo" rev-parse HEAD) == "$before" ]]
check "an amend! commit on the branch exits 2 and changes nothing" $?

# A failed git command must not look like an empty result.
git -C "$repo" reset -q --hard HEAD~1
before=$(git -C "$repo" rev-parse HEAD)
out=$(cd "$repo" && "$script" "$pushed" "$start" no-such-branch 2>&1); rc=$?
[[ $rc == 2 && $out == "not a branch: no-such-branch" ]]; check "a missing slice branch exits 2" $?
git -C "$repo" tag only-a-tag "$start"
out=$(cd "$repo" && "$script" "$pushed" "$start" only-a-tag 2>&1); rc=$?
[[ $rc == 2 && $out == "not a branch: only-a-tag" ]]; check "a tag does not count as the slice branch" $?
git -C "$repo" update-ref refs/tags/refs/heads/full-name "$start"
for name in full-name work~1; do
  out=$(cd "$repo" && "$script" "$pushed" "$start" "$name" 2>&1); rc=$?
  [[ $rc == 2 && $out == "not a branch: $name" ]]; check "$name does not count as a slice branch" $?
done
git -C "$repo" switch -q -c slice6
echo two >|"$repo/g.txt"
g_target=$(git -C "$repo" rev-parse HEAD~3)
git -C "$repo" commit -q -a --fixup="$g_target" -m "Fix g" -m "Fixup-Target: $g_target"
git -C "$repo" switch -q work
out=$(cd "$repo" && "$script" no-such-base "$before" slice6 2>&1); rc=$?
[[ $rc == 2 && $out == "not a commit: no-such-base" && $(git -C "$repo" rev-parse HEAD) == "$before" ]]
check "a missing rewrite base exits 2 and changes nothing" $?

# A fake git and grep that fail for the commands that match $FAIL_CMD, from call number $FAIL_FROM on.
mkdir -p "$base/bin"
real_git=$(command -v git)
real_grep=$(command -v grep)
export real_git real_grep
export calls=$base/calls
cat >"$base/bin/git" <<'EOS'
#!/usr/bin/env bash
# Call each real program by its full path: through PATH, the fake would call itself without end.
# shellcheck disable=SC2053
if [[ $* == $FAIL_CMD ]]; then
  echo call >>"$calls"
  if [[ $("$real_grep" -c call "$calls") -ge $FAIL_FROM ]]; then
    echo "fatal: fake failure" >&2
    exit 128
  fi
fi
real=real_${0##*/}
exec "${!real}" "$@"
EOS
chmod +x "$base/bin/git"
cp "$base/bin/git" "$base/bin/grep"
run_failing() { # call number, pattern of the git command, slice branch
  rm -f "$calls"
  out=$(cd "$repo" && FAIL_FROM=$1 FAIL_CMD=$2 PATH="$base/bin:$PATH" "$script" "$pushed" "$before" "$3" 2>&1); rc=$?
}
run_failing 1 'log --format=%s *..HEAD' slice6
[[ $rc == 2 && $(git -C "$repo" rev-parse HEAD) == "$before" ]]
check "a failed search for fixup commits exits 2 and changes nothing" $?
fails_unchanged() { # name, message, call number, pattern of the git command
  run_failing "$3" "$4" slice6
  [[ $rc == 1 && ${out##*$'\n'} == "FAILED $2: slice6"* && $(git -C "$repo" rev-parse HEAD) == "$before" ]]
  check "$1 exits 1 and changes nothing" $?
}
fails_unchanged "a failed list of the slice commits" "commit list" 1 'rev-list --reverse *'
fails_unchanged "a failed subject lookup" "commit lookup" 1 'log -1 --format=%s *'
fails_unchanged "a failed body lookup" "commit lookup" 1 'log -1 --format=%b*'
fails_unchanged "a failed trailer lookup" "commit lookup" 1 '*trailers:key=Fixup-Target*'
fails_unchanged "a failed target lookup" "target lookup" 2 'log --format=%s *..HEAD'
fails_unchanged "a failed target object lookup" "target lookup" 1 'cat-file *'
fails_unchanged "a failed ancestor lookup" "target lookup" 1 'merge-base --is-ancestor *'

# A conflict in a binary file leaves the version of the branch in the working tree.
git -C "$repo" switch -q -c slice7
printf 'a\0one' >"$repo/bin"
git -C "$repo" add bin
git -C "$repo" commit -q -m "add bin"
git -C "$repo" switch -q work
printf 'a\0two' >"$repo/bin"
git -C "$repo" add bin
git -C "$repo" commit -q -m "add other bin"
picked_on=$(git -C "$repo" rev-parse HEAD)
run_failing 1 'ls-files --unmerged' slice7
[[ $rc == 1 && ${out##*$'\n'} == "FAILED cherry-pick: slice7 "*" add bin" && $(git -C "$repo" rev-parse HEAD) == "$picked_on" ]] &&
  ! git -C "$repo" rev-parse -q --verify CHERRY_PICK_HEAD >/dev/null
check "a failed conflict lookup does not drop the commit" $?
git -C "$repo" cherry-pick --abort 2>/dev/null
git -C "$repo" reset -q --hard "$before"

# The second lookup of HEAD comes after the fold.
run_failing 2 'rev-parse HEAD' slice6
[[ $rc == 1 && ${out##*$'\n'} == "FAILED HEAD lookup: slice6 "* ]]; check "a failed HEAD lookup reports no fold" $?
git -C "$repo" reset -q --hard "$before"
out=$(cd "$repo" && "$script" "$pushed" "$before" slice6 2>&1); rc=$?
[[ $rc == 0 && $out == "folded: Fix g (into: feat)" ]]; check "slice 6 folds when git works" $?

# A failure after the cherry-pick: the last line tells the caller that the commit is on the branch.
git -C "$repo" reset -q --hard "$before"
leaves_fixup() { # name, message, slice branch
  [[ $rc == 1 && ${out##*$'\n'} == "FAILED $2: $3 "* && $(git -C "$repo" log -1 --format=%s) == fixup!* ]] &&
    [[ $(git -C "$repo" rev-parse HEAD~1) == "$before" ]]
  check "$1" $?
  git -C "$repo" reset -q --hard "$before"
}
printf '#!/bin/sh\necho "no rebase here" >&2\nexit 1\n' >"$repo/.git/hooks/pre-rebase"
chmod +x "$repo/.git/hooks/pre-rebase"
out=$(cd "$repo" && "$script" "$pushed" "$before" slice6 2>&1); rc=$?
[[ $out == *"no rebase here"* ]]; check "a refused rebase shows its error" $?
leaves_fixup "a refused rebase is not a fold conflict" rebase slice6
rm "$repo/.git/hooks/pre-rebase"
git -C "$repo" switch -q -c slice8
echo four >|"$repo/s.txt"
git -C "$repo" commit -q -a --fixup="$pushed" -m "Fix s" -m "Fixup-Target: $pushed"
git -C "$repo" switch -q work
run_failing 1 'commit --amend *' slice8
leaves_fixup "a failed amend is reported" "message change" slice8
run_failing 1 '-vE *Fixup-Target*' slice8
leaves_fixup "a failed trailer filter is reported" "message change" slice8

git -C "$repo" commit -q --allow-empty -m "fixup! same"
run_failing 1 '-?E ^(fixup|amend*' slice6
[[ $rc == 2 && $(git -C "$repo" log -1 --format=%s) == "fixup! same" ]]
check "a failed grep does not hide a fixup on the branch" $?

out=$("$script" one two 2>&1); rc=$?
[[ $rc == 2 ]]; check "too few arguments exit 2" $?

exit $fail
