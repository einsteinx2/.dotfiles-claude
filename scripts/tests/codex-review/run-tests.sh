#!/usr/bin/env bash
# Tests of codex-review.sh with a fake codex and a fake gh (tests/bin). Needs git, no Codex CLI.
# Usage: scripts/tests/codex-review/run-tests.sh

# Each check passes the result of its condition as $?, on purpose.
# The backticks in the grep patterns are Markdown, not command substitution.
# shellcheck disable=SC2319,SC2016
set -uo pipefail

tests_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
script="$tests_dir/../../codex-review.sh"
repo_root=$(cd -P "$tests_dir/../../.." && pwd -P)
base=$(mktemp -d "${TMPDIR:-/tmp}/codex-review-tests.XXXXXX") || exit 1
[[ -n $base && -d $base ]] || exit 1
trap 'rm -rf "$base"' EXIT
repo=$base/repo
# Keep the repository of the caller (GIT_DIR, GIT_INDEX_FILE, ...) out of the tests.
# shellcheck disable=SC2046
unset $(git rev-parse --local-env-vars)
export PATH="$tests_dir/bin:$PATH"
export TMPDIR=$base/tmp
export CODEX_HOME=$base/codex-home
# The script looks for the Codex skill in ~/.agents/skills: keep the real home out of the tests.
export HOME=$base/home
unset CR_DEEP_CODEX_SANDBOX
mkdir -p "$repo" "$TMPDIR" "$CODEX_HOME" "$HOME/.agents/skills" || exit 1
ln -s "$tests_dir/../../../codex/skills/cr-deep" "$HOME/.agents/skills/cr-deep"
ln -s "$tests_dir/../../../codex/skills/cr" "$HOME/.agents/skills/cr"

git -C "$repo" init -q -b main || exit 1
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
grep -qF ' -c approval_policy="never"' "$TMPDIR/last-args"; check "codex does not ask for approval" $?
watch_line=$(grep -n '^watch: tail -f ' <<<"$out" | cut -d: -f1)
report_line=$(grep -n '^report: ' <<<"$out" | cut -d: -f1)
[[ -n $watch_line && $watch_line -lt $report_line ]]; check "watch line before the report line" $?
[[ $(head -n 1 "$TMPDIR/last-prompt") == '$cr-deep --report-in-message' ]]; check "the prompt starts the skill cr-deep" $?
grep -q '` two$' "$TMPDIR/last-prompt" && ! grep -q '` one$' "$TMPDIR/last-prompt"; check "the prompt lists the commits of the scope" $?

out=$(HOME=$base/empty-home "$script" --base HEAD~1 "$repo" 2>&1); rc=$?
[[ $rc == 2 ]] && grep -q 'skill cr-deep is not linked: .*codex/skills/cr-deep ' <<<"$out"; check "a missing Codex skill exits 2" $?
mkdir -p "$base/a b/scripts"
cp "$script" "$base/a b/scripts/"
out=$(HOME=$base/empty-home "$base/a b/scripts/codex-review.sh" --base HEAD~1 "$repo" 2>&1); rc=$?
[[ $rc == 2 ]] && grep -qF '/a\ b/codex/skills/cr-deep ' <<<"$out"; check "the link command quotes a path with a space" $?
# A skill calls the script as ${CLAUDE_SKILL_DIR}/../../scripts, through the link of install.sh.
mkdir -p "$base/claude/skills"
ln -s "$repo_root/skills/cr-codex" "$base/claude/skills/cr-codex"
out=$(HOME=$base/empty-home "$base/claude/skills/cr-codex/../../scripts/codex-review.sh" --base HEAD~1 "$repo" 2>&1); rc=$?
[[ $rc == 2 ]] && grep -qF "ln -s $repo_root/codex/skills/cr-deep " <<<"$out"; check "the script finds the clone through the link of a skill" $?
mkdir -p "$base/codex-home-skill/skills"
ln -s "$tests_dir/../../../codex/skills/cr-deep" "$base/codex-home-skill/skills/cr-deep"
out=$(HOME=$base/empty-home CODEX_HOME=$base/codex-home-skill "$script" --base HEAD~1 "$repo" 2>&1); rc=$?
check "a skill in CODEX_HOME also works" $rc

# The skill cr: the handoff report of one reviewer, outside the repo root.
before=$(count_reports)
out=$("$script" --skill cr --base HEAD~1 "$repo" 2>&1); rc=$?
report=$(sed -n 's/^report: //p' <<<"$out")
check "cr run exits 0" $rc
[[ $(head -n 1 "$TMPDIR/last-prompt") == '$cr --report-in-message' ]]; check "the prompt starts the skill cr" $?
[[ $report == "$TMPDIR"/codex-cr-* && $(count_reports) == "$before" ]]; check "cr report in the temp dir" $?
[[ $(head -n 1 "$report") == 'Model: Codex fake-model, effort high' ]]; check "cr model line filled" $?
out=$(HOME=$base/empty-home "$script" --skill cr --base HEAD~1 "$repo" 2>&1); rc=$?
[[ $rc == 2 ]] && grep -q 'skill cr is not linked: .*codex/skills/cr ' <<<"$out"; check "a missing skill cr exits 2" $?
out=$(FAKE_NO_SUMMARY=1 "$script" --skill cr --base HEAD~1 "$repo" 2>&1); rc=$?
[[ $rc == 1 ]] && grep -q "no 'Main session:' lines" <<<"$out"; check "cr report with no handoff lines exits 1" $?
out=$("$script" --skill other --base HEAD~1 "$repo" 2>&1); rc=$?
[[ $rc == 2 ]]; check "unknown skill exits 2" $?
out=$(CR_DEEP_CODEX_SANDBOX=danger-full-access "$script" --fix --base HEAD~1 "$repo" 2>&1); rc=$?
[[ $rc == 2 ]] && grep -q 'only with --skill cr' <<<"$out"; check "--fix without the skill cr exits 2" $?
out=$("$script" --skill cr --fix --base HEAD~1 "$repo" 2>&1); rc=$?
[[ $rc == 2 ]] && grep -q 'needs CR_DEEP_CODEX_SANDBOX=danger-full-access' <<<"$out"; check "--fix in a read-only sandbox exits 2" $?
out=$(CR_DEEP_CODEX_SANDBOX=danger-full-access FAKE_TOUCH=a.txt "$script" --skill cr --fix --base HEAD~1 "$repo" 2>&1); rc=$?
check "cr --fix exits 0" $rc
[[ $(head -n 1 "$TMPDIR/last-prompt") == '$cr --report-in-message --fix' ]]; check "the prompt passes --fix" $?
! grep -q '^warning:' <<<"$out"; check "no warning for the changes of --fix" $?
git -C "$repo" checkout -q -- a.txt
out=$(CR_DEEP_CODEX_SANDBOX=danger-full-access FAKE_COMMIT=1 "$script" --skill cr --fix --base HEAD~1 "$repo" 2>&1); rc=$?
[[ $rc == 0 && $(git -C "$repo" log -1 --format=%s) == fake-fix ]] && ! grep -q '^warning:' <<<"$out"
check "no warning for a commit of --fix" $?
git -C "$repo" reset -q --soft HEAD~1
out=$(CR_DEEP_CODEX_SANDBOX=danger-full-access FAKE_SWITCH=1 "$script" --skill cr --fix --base HEAD~1 "$repo" 2>&1); rc=$?
grep -q '^warning: Codex changed the checkout (the branch changed' <<<"$out"; check "warning when --fix leaves the branch" $?
git -C "$repo" checkout -q main
git -C "$repo" branch -q -D fake-other
out=$(CR_DEEP_CODEX_SANDBOX=danger-full-access FAKE_FAIL=1 "$script" --skill cr --fix --base HEAD~1 "$repo" 2>&1); rc=$?
[[ $rc == 1 ]] && grep -q 'with --fix, Codex can have changed the checkout' <<<"$out"; check "a failed --fix run says to check the checkout" $?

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

# The default base. The branch is pushed, so it has no commits ahead of its upstream.
git init -q --bare -b main "$base/origin.git"
git -C "$repo" remote add origin "$base/origin.git"
git -C "$repo" push -q origin main 2>/dev/null
git -C "$repo" remote set-head origin main
git -C "$repo" switch -q -c batch
git -C "$repo" -c user.name=t -c user.email=t@t commit -q --allow-empty -m three
git -C "$repo" push -q -u origin batch 2>/dev/null
git -C "$repo" switch -q -c topic
git -C "$repo" -c user.name=t -c user.email=t@t commit -q --allow-empty -m four
git -C "$repo" push -q -u origin topic 2>/dev/null
out=$("$script" "$repo" 2>&1); rc=$?
check "a pushed branch has commits to review" $rc
grep -qF -- '- Base: `origin/main`' "$TMPDIR/last-prompt" && grep -q 'three$' "$TMPDIR/last-prompt"; check "default base is the default branch of origin" $?
out=$(FAKE_PR_BASE="batch" "$script" "$repo" 2>&1); rc=$?
grep -qF -- '- Base: `origin/batch`' "$TMPDIR/last-prompt" && ! grep -q 'three$' "$TMPDIR/last-prompt"; check "the base of the pull request wins" $?
out=$(FAKE_PR_BASE="not-fetched" "$script" "$repo" 2>&1); rc=$?
[[ $rc == 2 ]] && grep -q 'base not-fetched is not fetched' <<<"$out"; check "a pull request base that is not fetched exits 2" $?
# Round 2 passes the commit before the fixes as the base. An amend can have rewritten it.
before_fixes=$(git -C "$repo" rev-parse HEAD)
git -C "$repo" -c user.name=t -c user.email=t@t commit -q --amend --allow-empty -m "four fixed"
out=$(FAKE_PR_BASE="not-fetched" "$script" --skill cr --base "$before_fixes" --scope "Round 2: git diff $before_fixes HEAD" "$repo" 2>&1); rc=$?
[[ $rc == 0 ]] && grep -q 'four fixed$' "$TMPDIR/last-prompt" && ! grep -q 'three$' "$TMPDIR/last-prompt" &&
  grep -qF "from the user: Round 2: git diff $before_fixes HEAD" "$TMPDIR/last-prompt"; check "a base that an amend rewrote covers the new commit" $?
git -C "$repo" switch -q --detach topic
out=$("$script" "$repo" 2>&1); rc=$?
[[ $rc == 0 ]] && grep -qF -- '- Base: `origin/main`' "$TMPDIR/last-prompt"; check "default base with a detached HEAD" $?
git -C "$repo" switch -q topic
git -C "$repo" remote remove origin
out=$(FAKE_PR_BASE="batch" "$script" "$repo" 2>&1); rc=$?
[[ $rc == 0 ]] && grep -qF -- '- Base: `batch`' "$TMPDIR/last-prompt"; check "a local pull request base without origin" $?
# The system path has no gh on macOS, and its bash is 3.2.
mkdir "$base/no-gh"
ln -s "$tests_dir/bin/codex" "$base/no-gh/codex"
out=$(PATH="$base/no-gh:/usr/bin:/bin" "$script" "$repo" 2>&1); rc=$?
[[ $rc == 0 ]] && grep -qF -- '- Base: `main`' "$TMPDIR/last-prompt"; check "default base with no gh and no remote" $?
git -C "$repo" switch -q main

echo 'model_reasoning_effort = "xhigh"' >|"$CODEX_HOME/review.config.toml"
out=$("$script" --base HEAD~1 "$repo" 2>&1); rc=$?
! grep -q '^note:' <<<"$out"; check "no note with a profile" $?
grep -q ' -p review -s read-only' "$TMPDIR/last-args"; check "read-only with a profile" $?
grep -q '^resume: codex resume -p review -s read-only .*fake-session$' <<<"$out"; check "resume line with a profile" $?

out=$(CR_DEEP_CODEX_SANDBOX=danger-full-access "$script" --base HEAD~1 "$repo" 2>&1); rc=$?
grep -q ' -p review -s danger-full-access' "$TMPDIR/last-args"; check "CR_DEEP_CODEX_SANDBOX sets the sandbox" $?
grep -q '^resume: codex resume -p review -s danger-full-access .*fake-session$' <<<"$out"; check "resume line with CR_DEEP_CODEX_SANDBOX" $?

echo 'sandbox_mode = "danger-full-access"' >>"$CODEX_HOME/review.config.toml"
out=$("$script" --base HEAD~1 "$repo" 2>&1); rc=$?
grep -q ' -p review -s read-only' "$TMPDIR/last-args"; check "read-only also when the profile sets a sandbox" $?

out=$("$script" --help 2>&1); rc=$?
check "help exits 0" $rc
grep -q 'sandbox is read-only' <<<"$out" && grep -q '^# Exit 2:' <<<"$out"; check "help shows the whole header" $?

exit $fail
