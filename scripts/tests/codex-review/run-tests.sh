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
# With no double slash of a TMPDIR that ends in one: the script prints paths in this form.
base=$(cd "$base" && pwd) || exit 1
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
before=$(count_reports)
FAKE_HOLD=$hold "$script" --base HEAD~1 "$repo" >|"$early" 2>&1 &
script_pid=$!
seen=1
for ((i = 0; i < 300; i++)); do
  if grep -q '^session: fake-session$' "$early"; then seen=0; break; fi
  sleep 0.1
done
! grep -q '^report: ' "$early"; still_running=$?
[[ $(count_reports) == "$before" ]]; unfinished=$?
touch "$hold"
wait "$script_pid"; rc=$?
check "session line while codex runs" $seen
check "no report line before codex ends" $still_running
check "no unfinished report at the repo root while codex runs" $unfinished
check "held run exits 0" $rc

# A stopped script stops its Codex run too.
rm -f "$hold" "$repo"/code-review-*.md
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
[[ $(count_reports) == 0 && -z $(find "$TMPDIR" -name '*-report.md' -empty) ]]; check "a stopped script leaves no empty report" $?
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

out=$(FAKE_RUN='echo x >|code-review-main-other-2026-01-01-0000-codex.md' "$script" --base HEAD~1 "$repo" 2>&1); rc=$?
[[ $rc == 0 ]] && ! grep -q '^warning:' <<<"$out"; check "no warning on the report of another run" $?
out=$(FAKE_TOUCH=code-review-main-other-2026-01-01-0000-codex.md "$script" --base HEAD~1 "$repo" 2>&1); rc=$?
grep -q '^warning: Codex changed the checkout (the working tree changed)' <<<"$out"; check "warning on a changed report of an earlier run" $?
rm -f "$repo/code-review-main-other-2026-01-01-0000-codex.md"

echo one >"$repo/u.txt"
out=$(FAKE_TOUCH=u.txt "$script" --base HEAD~1 "$repo" 2>&1); rc=$?
grep -q '^warning:' <<<"$out"; check "warning on a changed untracked file" $?

# git hash-object cannot read these paths. They come before u.txt in the list of git.
ln -s missing "$repo/b-link"
git init -q "$repo/c-nested"
git -C "$repo/c-nested" -c user.name=t -c user.email=t@t commit -q --allow-empty -m nested
out=$("$script" --base HEAD~1 "$repo" 2>&1); rc=$?
[[ $rc == 0 ]] && ! grep -q '^warning:' <<<"$out"; check "no warning for an unchanged link and nested repository" $?
out=$(FAKE_TOUCH=u.txt "$script" --base HEAD~1 "$repo" 2>&1); rc=$?
grep -q '^warning: Codex changed the checkout (the working tree changed)' <<<"$out"
check "warning on a changed untracked file after a path that git cannot hash" $?
rm -rf "$repo/b-link" "$repo/c-nested"

# Two snapshots that fail in the same way are equal.
mkdir -p "$base/failing-git"
real_git=$(command -v git)
export real_git
cat >"$base/failing-git/git" <<'EOS'
#!/usr/bin/env bash
[[ " $* " != *" hash-object "* ]] || exit 128
exec "$real_git" "$@"
EOS
chmod +x "$base/failing-git/git"
out=$(PATH="$base/failing-git:$PATH" FAKE_TOUCH=u.txt "$script" --base HEAD~1 "$repo" 2>&1); rc=$?
[[ $rc == 0 ]] && grep -q '^warning: the script could not read the full working tree' <<<"$out"; check "warning when the snapshot fails" $?
rm -f "$repo/u.txt"
# The two failures below hide the change that the fake codex makes.
cat >|"$base/failing-git/git" <<'EOS'
#!/usr/bin/env bash
[[ "$*" != *"/c-nested/ rev-parse --verify --quiet HEAD" ]] || exit 128
exec "$real_git" "$@"
EOS
git init -q "$repo/c-nested"
git -C "$repo/c-nested" -c user.name=t -c user.email=t@t commit -q --allow-empty -m nested
out=$(PATH="$base/failing-git:$PATH" FAKE_RUN='git -C c-nested -c user.name=t -c user.email=t@t commit -q --allow-empty -m two' "$script" --base HEAD~1 "$repo" 2>&1); rc=$?
[[ $rc == 0 ]] && grep -q '^warning: the script could not read the full working tree' <<<"$out"; check "warning when HEAD of a nested repository is not readable" $?
rm -rf "$repo/c-nested"
mkdir -p "$base/failing-readlink"
printf '#!/bin/sh\nexit 1\n' >"$base/failing-readlink/readlink"
chmod +x "$base/failing-readlink/readlink"
ln -s one "$repo/b-link"
out=$(PATH="$base/failing-readlink:$PATH" FAKE_RUN='ln -sfn two b-link' "$script" --base HEAD~1 "$repo" 2>&1); rc=$?
[[ $rc == 0 ]] && grep -q '^warning: the script could not read the full working tree' <<<"$out"; check "warning when a link is not readable" $?
rm -f "$repo/b-link"

# Changes that the status of git does not show: each one is in a new folder or a nested repository.
mkdir "$repo/sub"
printf 'one\r\n' >"$repo/sub/a"
ln -s a "$repo/sub/link"
git init -q "$repo/sub/nested"
git -C "$repo/sub/nested" -c user.name=t -c user.email=t@t commit -q --allow-empty -m nested
git init -q "$repo/sub/no-commit"
echo one >"$repo/sub/nested/n"
echo one >"$repo/sub/no-commit/n"
git -C "$repo" config core.autocrlf true
out=$("$script" --base HEAD~1 "$repo" 2>&1); rc=$?
[[ $rc == 0 ]] && ! grep -q '^warning:' <<<"$out"; check "no warning for an unchanged new folder" $?
warns_after() { # name, command of the fake codex
  out=$(FAKE_RUN=$2 "$script" --base HEAD~1 "$repo" 2>&1); rc=$?
  [[ $rc == 0 ]] && grep -q '^warning: Codex changed the checkout (the working tree changed)' <<<"$out"; check "warning on $1" $?
}
warns_after "a renamed untracked file" 'mv sub/a sub/b'
warns_after "an untracked file that gets executable" 'chmod +x sub/b'
warns_after "changed line ends in an untracked file" 'printf "one\n" >|sub/b'
warns_after "a changed target of an untracked link" 'ln -sfn b sub/link'
warns_after "a changed file in a nested repository" 'echo two >|sub/nested/n'
warns_after "a new report file in a nested repository" 'echo x >|sub/nested/code-review-x-codex.md'
warns_after "a changed file in a nested repository with no commit" 'echo two >|sub/no-commit/n'
git -C "$repo" config --unset core.autocrlf
git init -q "$repo/module"
echo one >"$repo/module/m"
git -C "$repo/module" add m
git -C "$repo/module" -c user.name=t -c user.email=t@t commit -q -m module
git -C "$repo" add module 2>/dev/null
git -C "$repo" -c user.name=t -c user.email=t@t commit -q -m module
echo two >"$repo/module/m"
warns_after "a second change in a submodule" 'echo three >|module/m'
echo one >"$repo/module/u"
warns_after "a changed untracked file in a submodule" 'echo two >|module/u'
warns_after "a second untracked file in a submodule" 'echo one >module/v'
rm -rf "$repo/module"
git -C "$repo" reset -q --hard HEAD~1
echo staged >"$repo/a.txt"
git -C "$repo" add a.txt
echo working >"$repo/a.txt"
warns_after "a changed staged version" 'echo other >|a.txt && git add a.txt && echo working >|a.txt'
git -C "$repo" reset -q --hard

# root can read each file.
if [[ $EUID != 0 ]]; then
  for path in sub/b sub/nested; do
    chmod 000 "$repo/$path"
    out=$("$script" --base HEAD~1 "$repo" 2>&1); rc=$?
    chmod 755 "$repo/$path"
    [[ $rc == 0 ]] && grep -q '^warning: the script could not read the full working tree' <<<"$out"; check "warning when $path is not readable" $?
  done
fi
rm -rf "$repo/sub"

# A scope that names commits leaves the unrelated work in the checkout out of the review.
echo local >>"$repo/a.txt"
echo local >"$repo/u.txt"
head_sha=$(git -C "$repo" rev-parse HEAD)
for skill in cr-deep cr; do
  out=$("$script" --skill "$skill" --base HEAD~1 "$repo" 2>&1); rc=$?
  [[ $rc == 0 ]] && grep -qF -- '- Uncommitted changes (`git status' "$TMPDIR/last-prompt" && ! grep -q 'not part of this review' "$TMPDIR/last-prompt"; check "$skill: uncommitted changes are in the scope by default" $?
  out=$("$script" --skill "$skill" --base HEAD~1 --commits-only --scope "only the last commit" "$repo" 2>&1); rc=$?
  [[ $rc == 0 ]] && ! grep -qF -- '- Uncommitted changes (' "$TMPDIR/last-prompt" && grep -qF 'not part of this review' "$TMPDIR/last-prompt" &&
    grep -qF '`?? u.txt`' "$TMPDIR/last-prompt" && grep -qF 'from the user: only the last commit' "$TMPDIR/last-prompt"; check "$skill: --commits-only leaves out the uncommitted changes" $?
  grep -qF '` M a.txt`' "$TMPDIR/last-prompt" && grep -qF "git show $head_sha:<path>" "$TMPDIR/last-prompt" &&
    grep -qF 'A path that neither commit holds is not part of the review' "$TMPDIR/last-prompt"; check "$skill: the prompt covers changed files and new files" $?
done
out=$("$script" --base HEAD --commits-only "$repo" 2>&1); rc=$?
[[ $rc == 0 ]] && grep -q '^nothing to review: no commits in HEAD..HEAD$' <<<"$out"; check "--commits-only with no commits is nothing to review" $?
git -C "$repo" checkout -q -- a.txt

# The git config can hide an untracked file from `git status`.
git -C "$repo" config status.showUntrackedFiles no
out=$("$script" --base HEAD "$repo" 2>&1); rc=$?
[[ $rc == 0 ]] && grep -qF '`?? u.txt`' "$TMPDIR/last-prompt"; check "status.showUntrackedFiles=no hides no untracked file" $?
git -C "$repo" config --unset status.showUntrackedFiles

# A commit of --fix must not take staged work that is not in the scope.
git -C "$repo" add u.txt
out=$(CR_DEEP_CODEX_SANDBOX=danger-full-access FAKE_COMMIT=1 "$script" --skill cr --fix --base HEAD~1 --commits-only "$repo" 2>&1); rc=$?
[[ $rc == 2 && $(git -C "$repo" rev-parse HEAD) == "$head_sha" && $(git -C "$repo" diff --cached --name-only) == u.txt ]] &&
  grep -q '^the staged changes are not in the scope' <<<"$out"; check "--fix --commits-only with staged changes exits 2" $?
git -C "$repo" rm -q -f u.txt
# The git config can hide a staged submodule from `git diff`.
git -C "$repo" config diff.ignoreSubmodules all
git -C "$repo" update-index --add --cacheinfo "160000,$head_sha,sub"
out=$(CR_DEEP_CODEX_SANDBOX=danger-full-access FAKE_COMMIT=1 "$script" --skill cr --fix --base HEAD~1 --commits-only "$repo" 2>&1); rc=$?
[[ $rc == 2 && $(git -C "$repo" rev-parse HEAD) == "$head_sha" && -n $(git -C "$repo" ls-files sub) ]] &&
  grep -q '^the staged changes are not in the scope' <<<"$out"; check "--fix --commits-only with a hidden staged submodule exits 2" $?
git -C "$repo" -c user.name=t -c user.email=t@t commit -q -m sub
out=$("$script" --diff HEAD~1 "$repo" 2>&1); rc=$?
[[ $rc == 0 ]] && ! grep -q '^nothing to review' <<<"$out"; check "--diff with only a hidden submodule change" $?
git -C "$repo" reset -q --hard "$head_sha"
git -C "$repo" config --unset diff.ignoreSubmodules
out=$("$script" --base HEAD~1 --commits-only "$repo" 2>&1); rc=$?
[[ $rc == 0 ]] && grep -qF 'not part of this review' "$TMPDIR/last-prompt" && ! grep -qF 'git show' "$TMPDIR/last-prompt"; check "--commits-only in a clean checkout" $?

# The history has 2 commits, so HEAD~2 is the parent of the first one.
out=$("$script" --base HEAD~2 --commits-only "$repo" 2>&1); rc=$?
[[ $rc == 0 ]] && grep -q '` one$' "$TMPDIR/last-prompt" && grep -q '` two$' "$TMPDIR/last-prompt"; check "a count of all commits includes the first one" $?
first_sha=$(git -C "$repo" rev-parse HEAD~1)
out=$("$script" --base "$first_sha~1" --head "$first_sha" "$repo" 2>&1); rc=$?
[[ $rc == 0 ]] && grep -q '` one$' "$TMPDIR/last-prompt" && ! grep -q '` two$' "$TMPDIR/last-prompt"; check "a review of the first commit" $?
out=$("$script" --base HEAD~3 --commits-only "$repo" 2>&1); rc=$?
[[ $rc == 2 ]] && grep -q '^not a commit: HEAD~3$' <<<"$out"; check "a count above the history exits 2" $?
for ref in 'HEAD^!~1' 'HEAD~1..HEAD~1' '--all~2' 'HEAD^{tree}~0'; do
  out=$("$script" --base "$ref" --commits-only "$repo" 2>&1); rc=$?
  [[ $rc == 2 ]] && grep -qxF "not a commit: $ref" <<<"$out"; check "the base $ref exits 2" $?
done

# --head: a later commit and the checkout hold other versions of a.txt.
echo three >>"$repo/a.txt"
git -C "$repo" -c user.name=t -c user.email=t@t commit -q -am three
later_sha=$(git -C "$repo" rev-parse HEAD)
echo local >>"$repo/a.txt"
out=$("$script" --base "$head_sha~1" --head "$head_sha" "$repo" 2>&1); rc=$?
[[ $rc == 0 ]] && grep -q '` two$' "$TMPDIR/last-prompt" && ! grep -q '` three$' "$TMPDIR/last-prompt" &&
  grep -qF "git show $head_sha:<path>" "$TMPDIR/last-prompt" && grep -qF "ends at \`$head_sha\`" "$TMPDIR/last-prompt"; check "--head reviews an older commit" $?
out=$("$script" --base HEAD~1 --head no-such-ref "$repo" 2>&1); rc=$?
[[ $rc == 2 ]] && grep -q '^not a commit: no-such-ref$' <<<"$out"; check "bad head exits 2" $?
git -C "$repo" reset -q --hard "$head_sha"

# --diff: the branch lost a commit, so it has no commit after the merge base.
out=$("$script" --diff "$later_sha" "$repo" 2>&1); rc=$?
[[ $rc == 0 ]] && grep -qF "git diff $later_sha $head_sha" "$TMPDIR/last-prompt"; check "--diff reviews a branch that lost a commit" $?
out=$("$script" --diff HEAD "$repo" 2>&1); rc=$?
[[ $rc == 0 ]] && grep -q '^nothing to review: no difference between HEAD and HEAD$' <<<"$out"; check "--diff with no difference is nothing to review" $?
out=$("$script" --diff HEAD~1 --base HEAD~1 "$repo" 2>&1); rc=$?
[[ $rc == 2 ]] && grep -q 'not both' <<<"$out"; check "--diff with --base exits 2" $?

# The reviewed changes delete a file. The prompt must not put it out of the scope.
git -C "$repo" switch -q -c deleted
git -C "$repo" rm -q a.txt
git -C "$repo" -c user.name=t -c user.email=t@t commit -q -m "delete a"
echo local >"$repo/u.txt"
out=$("$script" --base HEAD~1 --commits-only "$repo" 2>&1); rc=$?
[[ $rc == 0 ]] && grep -qF "delete or rename, read the old version with \`git show $head_sha:<path>\`" "$TMPDIR/last-prompt"; check "the prompt covers a deleted file" $?
rm -f "$repo/u.txt"

# An amend of the first commit leaves no common commit.
git -C "$repo" switch -q --orphan new-root
git -C "$repo" -c user.name=t -c user.email=t@t commit -q --allow-empty -m root
old_root=$(git -C "$repo" rev-parse HEAD)
echo one >"$repo/a.txt"
git -C "$repo" add a.txt
git -C "$repo" -c user.name=t -c user.email=t@t commit -q --amend -m "root fixed"
out=$("$script" --diff "$old_root" "$repo" 2>&1); rc=$?
[[ $rc == 0 ]] && grep -qF "git diff $old_root $(git -C "$repo" rev-parse HEAD)" "$TMPDIR/last-prompt" &&
  grep -q '` root fixed$' "$TMPDIR/last-prompt"; check "--diff with an amended first commit" $?
out=$("$script" --base "$old_root" "$repo" 2>&1); rc=$?
[[ $rc == 2 ]] && grep -q 'have no common commit' <<<"$out"; check "--base with no common commit exits 2" $?
git -C "$repo" switch -q main
git -C "$repo" branch -q -D deleted new-root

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
! grep -q '^the final message of Codex: ' <<<"$out"; check "failure names no empty report" $?

before=$(count_reports)
out=$(FAKE_NO_SUMMARY=1 FAKE_TOUCH=a.txt "$script" --base HEAD~1 "$repo" 2>&1); rc=$?
[[ $rc == 1 ]]; check "report with no summary exits 1" $?
[[ $(count_reports) == "$before" ]]; check "bad report leaves the repo root" $?
moved=$(sed -n 's/^the final message of Codex: //p' <<<"$out")
[[ -n $moved && -s $moved ]]; check "bad report kept in the temp dir" $?
grep -q '^warning:' <<<"$out"; check "warning also on a failed run" $?
git -C "$repo" checkout -q -- a.txt

# Two runs in the same minute, with a relative TMPDIR: the prompt and the report need full paths.
mkdir "$base/fixed-date"
printf '#!/bin/sh\necho 2026-01-01-0000\n' >"$base/fixed-date/date"
chmod +x "$base/fixed-date/date"
before=$(count_reports)
first=$(cd "$base" && PATH="$base/fixed-date:$PATH" TMPDIR=tmp "$script" --base HEAD~1 "$repo" 2>/dev/null | sed -n 's/^report: //p')
second=$(cd "$base" && PATH="$base/fixed-date:$PATH" TMPDIR=tmp "$script" --base HEAD~1 "$repo" 2>/dev/null | sed -n 's/^report: //p')
[[ -s $first && -s $second && $first != "$second" && $(count_reports) == $((before + 2)) ]]; check "two runs in the same minute have two reports" $?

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
rm -f "$TMPDIR/last-prompt"
out=$(FAKE_GH_ERROR="error connecting to api.github.com" "$script" "$repo" 2>&1); rc=$?
[[ $rc == 2 && ! -e $TMPDIR/last-prompt ]] && grep -q 'pass --base <ref>' <<<"$out" &&
  grep -q '^error connecting to api.github.com$' <<<"$out"; check "a failed search for the pull request exits 2" $?
out=$(FAKE_GH_ERROR="none of the git remotes configured for this repository point to a known GitHub host." "$script" "$repo" 2>&1); rc=$?
[[ $rc == 0 ]] && grep -qF -- '- Base: `origin/main`' "$TMPDIR/last-prompt"; check "a repository on another host uses the default base" $?
rm -f "$TMPDIR/last-prompt"
out=$(FAKE_GH_ERROR="none of the git remotes configured for this repository correspond to the GH_HOST environment variable. Try adding a matching remote or unsetting the variable." "$script" "$repo" 2>&1); rc=$?
[[ $rc == 2 && ! -e $TMPDIR/last-prompt ]] && grep -q 'GH_HOST' <<<"$out"; check "a wrong GH_HOST exits 2" $?
out=$(FAKE_PR_BASE="batch" bash -C "$script" "$repo" 2>&1); rc=$?
[[ $rc == 0 ]] && grep -qF -- '- Base: `origin/batch`' "$TMPDIR/last-prompt"; check "noclobber does not stop the search for the pull request" $?
# Round 2 passes the commit before the fixes to --diff. An amend can have rewritten it.
before_fixes=$(git -C "$repo" rev-parse HEAD)
echo fixed >>"$repo/a.txt"
git -C "$repo" -c user.name=t -c user.email=t@t commit -q --amend -a -m "four fixed"
echo local >>"$repo/a.txt"
out=$(FAKE_PR_BASE="not-fetched" "$script" --skill cr --diff "$before_fixes" --scope "Round 2: git diff $before_fixes HEAD" "$repo" 2>&1); rc=$?
git -C "$repo" checkout -q -- a.txt
[[ $rc == 0 ]] && grep -qF "Diff to review: \`git diff $before_fixes $(git -C "$repo" rev-parse HEAD)\`" "$TMPDIR/last-prompt" &&
  grep -qF 'not part of this review' "$TMPDIR/last-prompt" && grep -q 'four fixed$' "$TMPDIR/last-prompt" && ! grep -q 'three$' "$TMPDIR/last-prompt" &&
  grep -qF "from the user: Round 2: git diff $before_fixes HEAD" "$TMPDIR/last-prompt"; check "--diff with a commit that an amend rewrote" $?
git -C "$repo" switch -q --detach topic
out=$(FAKE_GH_ERROR="could not determine current branch" "$script" "$repo" 2>&1); rc=$?
[[ $rc == 0 ]] && grep -qF -- '- Base: `origin/main`' "$TMPDIR/last-prompt"; check "default base with a detached HEAD" $?
git -C "$repo" switch -q topic
git -C "$repo" remote remove origin
out=$(FAKE_PR_BASE="batch" "$script" "$repo" 2>&1); rc=$?
[[ $rc == 0 ]] && grep -qF -- '- Base: `batch`' "$TMPDIR/last-prompt"; check "a local pull request base without origin" $?
# The programs of the system without its gh. On macOS, this bash is 3.2.
mkdir "$base/no-gh"
ln -s "$tests_dir/bin/codex" "$base/no-gh/codex"
# /bin can be a link to /usr/bin: then each name of /bin is there already.
ln -s /usr/bin/* "$base/no-gh/" 2>/dev/null
ln -s /bin/* "$base/no-gh/" 2>/dev/null
rm -f "$base/no-gh/gh"
! PATH=$base/no-gh command -v gh >/dev/null; check "the test path has no gh" $?
out=$(PATH="$base/no-gh" "$script" "$repo" 2>&1); rc=$?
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

# A component review: existing code, on a branch with no change.
git -C "$repo" switch -q --detach main
mkdir -p "$repo/pkg"
echo code >"$repo/pkg/b.go"
echo test >"$repo/pkg/b_test.go"
git -C "$repo" add pkg
git -C "$repo" -c user.name=t -c user.email=t@t commit -q -m component
out=$("$script" --component "Order book" --files pkg --files ':(exclude,glob)**/*_test.go' "$repo" 2>&1); rc=$?
list=$(sed -n 's/^- Files of the component: 1 files. The file `\(.*\)` lists them.*/\1/p' "$TMPDIR/last-prompt")
[[ $rc == 0 && $(cat "$list") == pkg/b.go ]]; check "--component lists the files of the pathspecs" $?
(cd "$base" && TMPDIR=tmp "$script" --component "Order book" --files pkg "$repo") >/dev/null 2>&1
grep -qF "The file \`$TMPDIR/codex-review-" "$TMPDIR/last-prompt"; check "the prompt names the list with its full path when TMPDIR is relative" $?
grep -q '^- Component to review: Order book\.' "$TMPDIR/last-prompt" && ! grep -qE '^- (Base|Commits to review)' "$TMPDIR/last-prompt"
check "the prompt names the component and no base" $?
[[ $(sed -n 's/^report: //p' <<<"$out") == */repo/code-review-HEAD-Order-book-*-codex.md ]]; check "the report name holds the component" $?
rm -f "$TMPDIR/last-prompt"
out=$("$script" --component "Order book" --files pkg --files nothing-here "$repo" 2>&1); rc=$?
[[ $rc == 2 && ! -e $TMPDIR/last-prompt ]] && grep -q "pathspec 'nothing-here' did not match" <<<"$out"; check "one --files with no match exits 2" $?
out=$("$script" --component "Order book" --files pkg --files ':(exclude)pkg' "$repo" 2>&1); rc=$?
[[ $rc == 2 && ! -e $TMPDIR/last-prompt ]] && grep -q 'no tracked file matches' <<<"$out"; check "a component with each file excluded exits 2" $?
echo local >>"$repo/a.txt"
out=$("$script" --component "Order book" --files pkg --files ':(exclude,glob)**/*.none' "$repo" 2>&1); rc=$?
[[ $rc == 0 ]] && grep -qF 'that is not in the list of the component is not part of this review' "$TMPDIR/last-prompt" && grep -qF '` M a.txt`' "$TMPDIR/last-prompt" &&
  ! grep -q '^- Uncommitted changes' "$TMPDIR/last-prompt"; check "uncommitted changes do not widen a component review" $?
git -C "$repo" checkout -q -- a.txt
out=$("$script" --component "$(printf 'long name %.0s' {1..30})" --files pkg "$repo" 2>&1); rc=$?
[[ $rc == 0 && -s $(sed -n 's/^report: //p' <<<"$out") ]]; check "a component with a long name has a report" $?
git -C "$repo" switch -q -c "$(printf '\342\202\254%.0s' {1..75})"
out=$("$script" --component "$(printf 'long name %.0s' {1..30})" --files pkg "$repo" 2>&1); rc=$?
name=$(basename "$(sed -n 's/^report: //p' <<<"$out")")
[[ $rc == 0 && -n $name && $(printf '%s' "$name" | wc -c) -le 255 ]]; check "a report name with characters of 3 bytes has at most 255 bytes" $?
git -C "$repo" switch -q --detach
# A quote in a name, and two files that are only in the index.
echo code >"$repo/pkg/\"q.go"
echo code >"$repo/pkg/gone.go"
echo code >"$repo/pkg/skipped.go"
git -C "$repo" add pkg
git -C "$repo" -c user.name=t -c user.email=t@t commit -q -m names
git -C "$repo" update-index --skip-worktree pkg/skipped.go
rm "$repo/pkg/gone.go" "$repo/pkg/skipped.go"
out=$("$script" --component "Order book" --files pkg --files ':(exclude,glob)**/*_test.go' "$repo" 2>&1); rc=$?
list=$(sed -n 's/^- Files of the component: 2 files. The file `\(.*\)` lists them.*/\1/p' "$TMPDIR/last-prompt")
[[ $rc == 0 && $(cat "$list") == $'pkg/"q.go\npkg/b.go' ]]; check "the list holds each name as it is, and only files of the checkout" $?
grep -q '^note: no file in the checkout.*pkg/gone.go$' <<<"$out" && grep -q '^note: no file in the checkout.*pkg/skipped.go$' <<<"$out"; check "a note names each file that is not in the checkout" $?
rm -f "$TMPDIR/last-prompt"
out=$("$script" --component "Order book" --files pkg/gone.go "$repo" 2>&1); rc=$?
[[ $rc == 2 && ! -e $TMPDIR/last-prompt ]] && grep -q 'no tracked file matches' <<<"$out"; check "a component with no file in the checkout exits 2" $?
git -C "$repo" update-index --no-skip-worktree pkg/skipped.go
git -C "$repo" reset -q --hard HEAD~1
out=$("$script" --component "Order book" "$repo" 2>&1); rc=$?
[[ $rc == 2 ]] && grep -q 'needs --component and --files' <<<"$out"; check "--component without --files exits 2" $?
out=$("$script" --component "Order book" --files pkg --base HEAD~1 "$repo" 2>&1); rc=$?
[[ $rc == 2 ]] && grep -q 'use no --base' <<<"$out"; check "--component with --base exits 2" $?
out=$("$script" --component "Order book" --files pkg --findings-dir "$base/findings" "$repo" 2>&1); rc=$?
[[ $rc == 2 && ! -e $base/findings ]] && grep -q 'cannot write there' <<<"$out"; check "--findings-dir in a read-only sandbox exits 2" $?
out=$(CR_DEEP_CODEX_SANDBOX=danger-full-access FAKE_FINDINGS=$base/findings "$script" --component "Order book" --files pkg --findings-dir "$base/findings" "$repo" 2>&1); rc=$?
report=$(sed -n 's/^report: //p' <<<"$out")
[[ $rc == 0 ]] && grep -qxF '### F1. Lost order' "$report" && grep -qxF -- '- **Location:** pkg/b.go:1' "$report" && grep -qxF -- '- **Suggested fix:** Keep the order.' "$report"
check "the findings come from the findings directory" $?
grep -qF -- "- Findings directory: \`$(cd "$base/findings" && pwd -P)\`" "$TMPDIR/last-prompt"; check "the prompt names the findings directory" $?
rm -f "$TMPDIR/last-prompt"
mkdir "$base/findings-empty"
out=$(CR_DEEP_CODEX_SANDBOX=danger-full-access "$script" --component "Order book" --files pkg --findings-dir "$base/findings-empty" "$repo" 2>&1); rc=$?
[[ $rc == 2 && ! -e $TMPDIR/last-prompt ]] && grep -q 'must not exist yet' <<<"$out"; check "a findings directory of another run exits 2" $?
# On a file system that ignores case, REPO is the repository too.
for path in repo REPO; do
  [[ -d $base/$path ]] || continue
  out=$(CR_DEEP_CODEX_SANDBOX=danger-full-access "$script" --component "Order book" --files pkg --findings-dir "$base/$path/new/findings" "$repo" 2>&1); rc=$?
  [[ $rc == 2 && ! -e $TMPDIR/last-prompt && ! -e $repo/new ]] && grep -q 'must be outside the repository' <<<"$out"; check "a findings directory in $path exits 2 and makes no folder" $?
done
rm -f "$repo"/code-review-*.md
out=$(CR_DEEP_CODEX_SANDBOX=danger-full-access "$script" --component "Order book" --files pkg --findings-dir "$base/findings1" "$repo" 2>&1); rc=$?
[[ $rc == 1 && $(count_reports) == 0 ]] && grep -q "has no '## Findings' section" <<<"$out"; check "a short final message with no full report exits 1" $?
out=$(CR_DEEP_CODEX_SANDBOX=danger-full-access FAKE_PARTIAL=1 FAKE_FINDINGS=$base/findings3 FAKE_FULL_MESSAGE=1 "$script" --component "Order book" --files pkg --findings-dir "$base/findings3" "$repo" 2>&1); rc=$?
[[ $rc == 1 && $(count_reports) == 0 ]] && grep -q "has no '### Info' section" <<<"$out"; check "a report.md that is not complete exits 1" $?
out=$(FAKE_PARTIAL=1 "$script" --base HEAD~1 "$repo" 2>&1); rc=$?
[[ $rc == 1 && $(count_reports) == 0 ]] && grep -q "has no '### Info' section" <<<"$out"; check "a final message that is not complete exits 1" $?
out=$(CR_DEEP_CODEX_SANDBOX=danger-full-access FAKE_RUN="mkdir '$base/findings4/report.md'" "$script" --component "Order book" --files pkg --findings-dir "$base/findings4" "$repo" 2>&1); rc=$?
[[ $rc == 1 && $(count_reports) == 0 ]] && grep -q '^findings up to the stop: .*/findings4$' <<<"$out" &&
  grep -q '^resume: codex resume .*fake-session$' <<<"$out"; check "a report.md that is not readable exits 1 and names the findings" $?
out=$(CR_DEEP_CODEX_SANDBOX=danger-full-access FAKE_FULL_MESSAGE=1 "$script" --component "Order book" --files pkg --findings-dir "$base/findings5" "$repo" 2>&1); rc=$?
[[ $rc == 0 ]] && grep -q '^## Findings$' "$(sed -n 's/^report: //p' <<<"$out")"; check "a full final message needs no report.md" $?
rm -f "$repo"/code-review-*.md
out=$(CR_DEEP_CODEX_SANDBOX=danger-full-access FAKE_FAIL=1 "$script" --component "Order book" --files pkg --findings-dir "$base/findings2" "$repo" 2>&1); rc=$?
[[ $rc == 1 && $(count_reports) == 0 ]] && grep -q "^findings up to the stop: .*/findings2$" <<<"$out" &&
  grep -q '^resume: codex resume .*fake-session$' <<<"$out"; check "a failed component review names its findings and the session" $?
git -C "$repo" switch -q main

out=$("$script" --help 2>&1); rc=$?
check "help exits 0" $rc
grep -q 'sandbox is read-only' <<<"$out" && grep -q '^# Exit 2:' <<<"$out"; check "help shows the whole header" $?

exit $fail
