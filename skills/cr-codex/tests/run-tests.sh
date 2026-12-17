#!/usr/bin/env bash
# Tests of codex-review.sh with a fake codex (tests/bin/codex). Needs git, no Codex CLI.
# Usage: skills/cr-codex/tests/run-tests.sh

# Each check passes the result of its condition as $?, on purpose.
# shellcheck disable=SC2319
set -uo pipefail

tests_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
script="$tests_dir/../codex-review.sh"
base=$(mktemp -d "${TMPDIR:-/tmp}/cr-codex-tests.XXXXXX")
trap 'rm -rf "$base"' EXIT
repo=$base/repo
export PATH="$tests_dir/bin:$PATH"
export TMPDIR=$base/tmp
export CODEX_HOME=$base/codex-home
mkdir -p "$repo" "$TMPDIR" "$CODEX_HOME"

git -C "$repo" init -q -b main
echo one >"$repo/a.txt"
git -C "$repo" add a.txt
git -C "$repo" -c user.name=t -c user.email=t@t commit -q -m one
echo two >>"$repo/a.txt"
git -C "$repo" -c user.name=t -c user.email=t@t commit -q -am two

fail=0
check() { # name, exit status of the condition
  if [[ $2 == 0 ]]; then echo "PASS $1"; else echo "FAIL $1"; fail=1; fi
}
count_reports() { find "$repo" -maxdepth 1 -name 'code-review-*.md' | wc -l | tr -d ' '; }

out=$("$script" --base HEAD~1 "$repo" 2>&1); rc=$?
report=$(sed -n 's/^report: //p' <<<"$out")
check "clean run exits 0" $rc
grep -q 'Codex fake-model, effort high' "$report"; check "reviewer line filled" $?
! grep -q '^warning:' <<<"$out"; check "no warning on a clean run" $?
grep -q '^note: .*review.config.toml not found' <<<"$out"; check "note without a profile" $?
grep -q '^resume: codex resume -s read-only .*fake-session$' <<<"$out"; check "resume line without a profile" $?
grep -q ' -s read-only' "$TMPDIR/last-args" && ! grep -q ' -p review' "$TMPDIR/last-args"; check "read-only without a profile" $?
watch_line=$(grep -n '^watch: tail -f ' <<<"$out" | cut -d: -f1)
report_line=$(grep -n '^report: ' <<<"$out" | cut -d: -f1)
[[ -n $watch_line && $watch_line -lt $report_line ]]; check "watch line before the report line" $?

# The script names the session while Codex still runs: the fake holds until the test sees it.
hold=$base/hold
early=$base/early.out
FAKE_HOLD=$hold "$script" --base HEAD~1 "$repo" >|"$early" 2>&1 &
script_pid=$!
seen=1
for ((i = 0; i < 300; i++)); do
  if grep -q '^session: fake-session$' "$early"; then seen=0; break; fi
  sleep 0.1
done
! grep -q '^report: ' "$early"; still_running=$?
touch "$hold"
wait "$script_pid"; rc=$?
check "session line while codex runs" $seen
check "no report line before codex ends" $still_running
check "held run exits 0" $rc

# A stopped script stops its Codex run too.
rm -f "$hold"
FAKE_HOLD=$hold "$script" --base HEAD~1 "$repo" >|"$early" 2>&1 &
script_pid=$!
for ((i = 0; i < 300; i++)); do
  if grep -q '^session: fake-session$' "$early"; then break; fi
  sleep 0.1
done
codex_pid=$(<"$TMPDIR/codex.pid")
kill -TERM "$script_pid"
wait "$script_pid" 2>/dev/null
stopped=1
for ((i = 0; i < 50; i++)); do
  if ! kill -0 "$codex_pid" 2>/dev/null; then stopped=0; break; fi
  sleep 0.1
done
check "a stopped script stops codex" $stopped
touch "$hold"

out=$("$script" --model gpt-x --effort low --base HEAD~1 "$repo" 2>&1); rc=$?
grep -qF ' -m gpt-x -c model_reasoning_effort="low"' "$TMPDIR/last-args"; check "model and effort reach codex" $?
grep -qF 'resume: codex resume -s read-only -m gpt-x -c model_reasoning_effort=\"low\" -C ' <<<"$out"; check "resume line keeps the model and the effort" $?

out=$(FAKE_TOUCH=a.txt "$script" --base HEAD~1 "$repo" 2>&1); rc=$?
check "changed tree exits 0" $rc
grep -q '^warning: Codex changed the checkout (the working tree changed)' <<<"$out"; check "warning on a changed file" $?
git -C "$repo" checkout -q -- a.txt

out=$(FAKE_TOUCH=new.txt "$script" --base HEAD~1 "$repo" 2>&1); rc=$?
grep -q '^warning:' <<<"$out"; check "warning on a new untracked file" $?
rm -f "$repo/new.txt"

echo one >"$repo/u.txt"
out=$(FAKE_TOUCH=u.txt "$script" --base HEAD~1 "$repo" 2>&1); rc=$?
grep -q '^warning:' <<<"$out"; check "warning on a changed untracked file" $?
rm -f "$repo/u.txt"

out=$(FAKE_SWITCH=1 "$script" --base HEAD~1 "$repo" 2>&1); rc=$?
grep -q '^warning: Codex changed the checkout (HEAD moved' <<<"$out"; check "warning on a branch switch" $?
git -C "$repo" checkout -q main
git -C "$repo" branch -q -D fake-other

out=$(FAKE_MANY_MODEL=1 "$script" --base HEAD~1 "$repo" 2>&1); rc=$?
check "many model lines exit 0" $rc
grep -q '^model: fake-model$' <<<"$out"; check "first model line wins" $?

out=$(FAKE_FAIL=1 "$script" --base HEAD~1 "$repo" 2>&1); rc=$?
[[ $rc == 1 ]]; check "codex failure exits 1" $?
grep -q 'boom' <<<"$out"; check "failure prints the log tail" $?

before=$(count_reports)
out=$(FAKE_NO_SUMMARY=1 FAKE_TOUCH=a.txt "$script" --base HEAD~1 "$repo" 2>&1); rc=$?
[[ $rc == 1 ]]; check "report with no summary exits 1" $?
[[ $(count_reports) == "$before" ]]; check "bad report leaves the repo root" $?
moved=$(sed -n 's/^the report moved to //p' <<<"$out")
[[ -n $moved && -s $moved ]]; check "bad report kept in the temp dir" $?
grep -q '^warning:' <<<"$out"; check "warning also on a failed run" $?
git -C "$repo" checkout -q -- a.txt

out=$("$script" --base HEAD "$repo" 2>&1); rc=$?
grep -q '^nothing to review' <<<"$out"; check "report files alone are nothing to review" $?

out=$("$script" --effort 2>&1); rc=$?
[[ $rc == 2 ]]; check "missing option value exits 2" $?

out=$("$script" --base no-such-ref "$repo" 2>&1); rc=$?
[[ $rc == 2 ]]; check "bad base exits 2" $?

out=$("$script" "$TMPDIR" 2>&1); rc=$?
[[ $rc == 2 ]]; check "no git repository exits 2" $?

echo 'model_reasoning_effort = "xhigh"' >|"$CODEX_HOME/review.config.toml"
out=$("$script" --base HEAD~1 "$repo" 2>&1); rc=$?
! grep -q '^note:' <<<"$out"; check "no note with a profile" $?
grep -q ' -p review -s read-only' "$TMPDIR/last-args"; check "read-only with a profile that sets no sandbox" $?
grep -q '^resume: codex resume -p review -s read-only .*fake-session$' <<<"$out"; check "resume line with a profile" $?

printf '# sandbox_mode = "danger-full-access"\n' >>"$CODEX_HOME/review.config.toml"
out=$("$script" --base HEAD~1 "$repo" 2>&1); rc=$?
grep -q ' -p review -s read-only' "$TMPDIR/last-args"; check "read-only with a commented sandbox_mode" $?

printf '[sandbox_workspace_write]\nsandbox_mode = "danger-full-access"\n' >>"$CODEX_HOME/review.config.toml"
out=$("$script" --base HEAD~1 "$repo" 2>&1); rc=$?
grep -q ' -p review -s read-only' "$TMPDIR/last-args"; check "read-only with sandbox_mode below a table" $?

printf 'model_reasoning_effort = "xhigh"\n  sandbox_mode = "danger-full-access"\n' >|"$CODEX_HOME/review.config.toml"
out=$("$script" --base HEAD~1 "$repo" 2>&1); rc=$?
grep -q ' -p review' "$TMPDIR/last-args" && ! grep -q ' -s ' "$TMPDIR/last-args"; check "the profile sandbox wins when it sets one" $?
grep -q '^resume: codex resume -p review -C .*fake-session$' <<<"$out"; check "resume line with the profile sandbox" $?

out=$("$script" --help 2>&1); rc=$?
check "help exits 0" $rc
grep -q 'sandbox is read-only' <<<"$out" && grep -q '^# Exit 2:' <<<"$out"; check "help shows the whole header" $?

exit $fail
