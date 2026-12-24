#!/usr/bin/env bash
# Tests of update.sh in a temporary clone with a fake install.sh. Needs only git.
# Usage: scripts/tests/update/run-tests.sh

# Each check passes the result of its condition as $?, on purpose.
# shellcheck disable=SC2319
set -uo pipefail

tests_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
base=$(mktemp -d "${TMPDIR:-/tmp}/update-tests.XXXXXX") || exit 1
[[ -n $base && -d $base ]] || exit 1
trap 'rm -rf "$base"' EXIT
# Keep the repository of the caller (GIT_DIR, GIT_INDEX_FILE, ...) and the git settings of the
# user out of the tests.
# shellcheck disable=SC2046
unset $(git rev-parse --local-env-vars)
export HOME=$base/home GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
upstream=$base/upstream
clone=$base/clone
mkdir -p "$HOME" "$upstream/skills/changed" "$upstream/rules" "$base/bin" || exit 1

fail=0
check() { # name, exit status of the condition
  if [[ $2 == 0 ]]; then echo "PASS $1"; else echo "FAIL $1"; fail=1; fi
}

git -C "$upstream" init -q -b main || exit 1
cp "$tests_dir/../../../update.sh" "$upstream/update.sh"
printf '#!/usr/bin/env bash\necho "fake install"\n' >"$upstream/install.sh"
chmod +x "$upstream/install.sh"
echo one >"$upstream/skills/changed/SKILL.md"
echo one >"$upstream/rules/removed.md"
git -C "$upstream" add .
git -C "$upstream" commit -q -m one
git clone -q "$upstream" "$clone" || exit 1
before=$(git -C "$clone" rev-parse HEAD)
echo two >"$upstream/skills/changed/SKILL.md"
echo two >"$upstream/skills/changed/side.md"
echo one >"$upstream/rules/added.md"
echo new >"$upstream/rules/café.md"
# With the same content in added.md, git sees a rename.
git -C "$upstream" rm -q rules/removed.md
git -C "$upstream" add .
git -C "$upstream" commit -q -m two

out=$("$clone/update.sh" --check 2>&1); rc=$?
check "--check exits 0" $rc
items=$(sed -n '/^Changed items:$/,/^$/p' <<<"$out")
[[ $items == $'Changed items:\n  added    rule added.md\n  added    rule café.md\n  removed  rule removed.md\n  changed  skill changed' ]]
check "the summary names each item one time" $?

# A fake git that fails for the commands that match $FAIL_CMD.
real_git=$(command -v git)
export real_git
cat >"$base/bin/git" <<'EOS'
#!/usr/bin/env bash
# shellcheck disable=SC2053
if [[ $* == $FAIL_CMD ]]; then
  echo "fatal: fake failure" >&2
  exit 128
fi
exec "$real_git" "$@"
EOS
chmod +x "$base/bin/git"
stops_at() { # name, pattern of the git command, message
  out=$(FAIL_CMD=$2 PATH="$base/bin:$PATH" "$clone/update.sh" --yes 2>&1); rc=$?
  [[ $rc == 1 && $(git -C "$clone" rev-parse HEAD) == "$before" ]] && grep -q "^error: $3" <<<"$out" &&
    ! grep -qE '\(none\)|^  (added|removed|changed) |fake install' <<<"$out"
  check "$1 stops the update" $?
}
stops_at "a failed list of the changes" '*diff --name-only *HEAD* -- skills agents rules' 'cannot list the changes'
stops_at "a failed lookup of an old item" '*ls-tree * HEAD -- *' 'cannot look up rules/added.md'
stops_at "a failed lookup of a new item" "*ls-tree * $(git -C "$upstream" rev-parse HEAD) -- *" 'cannot look up rules/added.md'

out=$(FAIL_CMD='' PATH="$base/bin:$PATH" "$clone/update.sh" --yes 2>&1); rc=$?
[[ $rc == 0 && $(git -C "$clone" rev-parse HEAD) == "$(git -C "$upstream" rev-parse HEAD)" ]] &&
  grep -q '^fake install$' <<<"$out"; check "the update works when git works" $?

exit $fail
