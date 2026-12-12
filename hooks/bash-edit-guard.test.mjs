import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { test } from 'node:test'
import { fileURLToPath } from 'node:url'

import { check } from './bash-edit-guard.mjs'

const HOOK = fileURLToPath(new URL('./bash-edit-guard.mjs', import.meta.url))

const refused = [
  ['sed -i', `sed -i '' 's/a/b/g' /repo/file.go`],
  ['sed -i with a suffix', `sed -i.bak -e 's/a/b/' /repo/file.go`],
  ['sed with a flag cluster', `sed -Ei 's/a/b/' /repo/file.go`],
  ['sed --in-place', `sed --in-place 's/a/b/' /repo/file.go`],
  ['BSD sed -I', `sed -I '' 's/a/b/' /repo/file.go`],
  ['sed -i after a variable and a chain', `B=/repo; gofmt -w $B/a.go; sed -i '' 's|a|b|' $B/a.go`],
  ['sed -i behind xargs', `grep -rl old /repo | xargs sed -i '' 's/old/new/'`],
  ['sed -i behind find -exec', `find /repo -name '*.go' -exec sed -i '' 's/a/b/' {} +`],
  ['perl -pi', `perl -pi -e 's/a/b/' /repo/file.go`],
  ['perl -i -pe', `perl -i -pe 's/a/b/' /repo/file.go`],
  ['perl -0pi', `perl -0pi -e 's/a/b/' /repo/file.go`],
  ['awk -i inplace', `gawk -i inplace '{print}' /repo/file`],
  ['python heredoc', `python3 - <<'EOF'\np='/repo/a.go'\ns=open(p).read()\nopen(p,'w').write(s)\nEOF`],
  ['python heredoc with -I', `python3 -I - "$B" <<'PY'\nimport sys\nPY`],
  ['python heredoc after cd', `cd /repo && python3 - <<'EOF'\nprint(1)\nEOF\ngofmt -w a.go`],
  ['python heredoc with no dash', `python3 <<EOF\nprint(1)\nEOF`],
  ['node heredoc', `node - <<'EOF'\nconsole.log(1)\nEOF`],
  ['bash heredoc', `bash <<'EOF'\necho hi\nEOF`],
  ['bash -s heredoc', `bash -s -- a b <<'EOF'\necho "$1"\nEOF`],
  ['bash -euo pipefail heredoc', `bash -euo pipefail <<'EOF'\necho hi\nEOF`],
  ['node --input-type heredoc', `node --input-type=module <<'EOF'\nconsole.log(1)\nEOF`],
  ['deno run - heredoc', `deno run - <<'EOF'\nconsole.log(1)\nEOF`],
  ['python -c with shutil.copy', `python3 -c "import shutil; shutil.copy('/a', '/repo/b')"`],
  ['python -c that writes', `python3 -c "import pathlib; pathlib.Path('/repo/a').write_text('x')"`],
  ['python -c with open w', `python3 -c "open('/repo/a', 'w').write('x')"`],
  ['node -e that writes', `node -e 'require("fs").writeFileSync("/repo/a", "x")'`],
  ['long python -c', `python3 -c '${'x = 1\n'.repeat(11)}'`],
  ['bash -c that holds sed -i', `bash -c 'set -e; sed -i "" s/a/b/ /repo/a'`],
  ['cat heredoc to a file', `cat > /repo/new.ts <<'EOF'\nexport const a = 1\nEOF`],
  ['cat heredoc, redirect after', `cat <<'EOF' >> /repo/notes.md\ntext\nEOF`],
  ['cat heredoc with >|', `cat >| /tmp/x/shot.mjs <<'EOF'\nconsole.log(1)\nEOF`],
  ['tee heredoc', `tee /repo/new.ts <<'EOF'\nx\nEOF`],
  ['printf to a file', `printf '%s\\n' '{' '}' >| 2026-12-12-entry.json`],
  ['echo appended to a file', `echo "line" >> /repo/README.md`],
  ['echo to a variable path', `echo x > $W/file.txt`],
  ['echo to a braced variable path', `echo x > \${W}/file.txt`],
]

const passed = [
  ['sed that prints', `sed -n '10,30p' /repo/file.go`],
  ['sed in a pipe', `git -C /repo log --oneline | sed 's/^/  /'`],
  ['sed -e with an i in the script', `sed -e 's/x/i/' /repo/file`],
  ['perl that prints', `perl -lne 'print if /x/' /repo/file`],
  ['perl with a module', `perl -MList::Util=sum -e 'print sum(1,2)'`],
  ['grep for the text sed -i', `grep -rn 'sed -i' /repo/scripts`],
  ['commit message that names sed -i', `git -C /repo commit -m "Replace sed -i with perl -pi; python3 - <<EOF"`],
  ['commit with a cat heredoc', `git commit -m "$(cat <<'EOF'\nFix the thing\n\nsed -i is gone; echo > file too\nEOF\n)"`],
  ['commit message on stdin', `git -C /repo commit -F - <<'EOF'\nSubject\n\ncat > file <<EOF\nEOF`],
  ['PR body on stdin', `gh pr create --title x --body-file - <<'EOF'\npython3 - <<PY\nsed -i\nEOF`],
  ['heredoc to a remote shell', `ssh host 'bash -s' <<'EOF'\nsed -i s/a/b/ /etc/x\nEOF`],
  ['cat heredoc into a pipe', `cat <<'EOF' | kubectl apply -f -\nkind: Pod\nEOF`],
  ['short python -c that prints', `curl -s http://localhost:1/x | python3 -c 'import sys,json; print(json.load(sys.stdin)["token"])'`],
  ['python -c that writes to stdout', `python3 -c 'import sys; sys.stdout.write("x")'`],
  ['python script by path', `python3 /tmp/scratch/scan.py /repo 14`],
  ['node script by path', `node /repo/scripts/build.mjs --out /repo/dist`],
  ['python script by path with heredoc data', `python3 /tmp/scratch/scan.py <<'EOF'\na\nEOF`],
  ['node script by path with heredoc data', `node /repo/scripts/x.mjs <<'EOF'\na\nEOF`],
  ['bash script by path with heredoc data', `bash /tmp/scratch/run.sh <<'EOF'\ny\nEOF`],
  ['python -m with heredoc data', `python3 -m json.tool <<'EOF'\n{"a": 1}\nEOF`],
  ['python -c with heredoc data', `python3 -c 'import sys; print(sys.stdin.read())' <<'EOF'\na\nEOF`],
  ['perl -ne with heredoc data', `perl -ne 'print if /a/' <<'EOF'\na\nEOF`],
  ['python -c with shutil.which', `python3 -c 'import shutil; print(shutil.which("git"))'`],
  ['echo to the terminal', `echo "done"`],
  ['echo to stderr', `echo "warn" >&2`],
  ['echo with > inside quotes', `echo "a > b"`],
  ['echo to a scratch log', `echo "exit=$?" >> /private/tmp/claude-501/s/1/scratchpad/run.log`],
  ['echo to a braced TMPDIR', `echo "exit=$?" >> \${TMPDIR}/run.log`],
  ['echo to a job log',`echo "exit $?" >> /Users/me/.claude/jobs/55b00422/tmp/run4.log`],
  ['program output to a file', `go -C /repo test ./... > /repo/test.log 2>&1`],
  ['tee a log', `npm --prefix /repo run build 2>&1 | tee /tmp/build.log`],
  ['here-string', `grep -c x <<< "$text"`],
  ['conflict markers', `grep -n '^<<<<<<<' /repo/a.go`],
  ['gofmt -w', `gofmt -w /repo/a.go`],
  ['comment that names sed -i', `ls /repo # sed -i would be wrong here`],
  ['sips', `sips -i /repo/icon.png`],
]

for (const [name, command] of refused) {
  test(`refuses: ${name}`, () => {
    assert.equal(typeof check(command), 'string')
  })
}

for (const [name, command] of passed) {
  test(`passes: ${name}`, () => {
    assert.equal(check(command), null)
  })
}

function run(event) {
  return spawnSync(process.execPath, [HOOK], { input: JSON.stringify(event), encoding: 'utf8' })
}

test('the hook answers deny with a reason', () => {
  const r = run({ tool_name: 'Bash', tool_input: { command: `sed -i '' s/a/b/ /repo/a` } })
  assert.equal(r.status, 0)
  const answer = JSON.parse(r.stdout).hookSpecificOutput
  assert.equal(answer.hookEventName, 'PreToolUse')
  assert.equal(answer.permissionDecision, 'deny')
  assert.match(answer.permissionDecisionReason, /Edit tool/)
})

test('the hook gives no answer for a permitted command', () => {
  const r = run({ tool_name: 'Bash', tool_input: { command: 'git status' } })
  assert.equal(r.status, 0)
  assert.equal(r.stdout, '')
})

test('the hook gives no answer for another tool', () => {
  const r = run({ tool_name: 'Edit', tool_input: { command: `sed -i '' s/a/b/ /repo/a` } })
  assert.equal(r.status, 0)
  assert.equal(r.stdout, '')
})

test('the hook gives no answer when CLAUDE_BASH_EDIT_GUARD is off', () => {
  const r = spawnSync(process.execPath, [HOOK], {
    input: JSON.stringify({ tool_name: 'Bash', tool_input: { command: `sed -i '' s/a/b/ /repo/a` } }),
    encoding: 'utf8',
    env: { ...process.env, CLAUDE_BASH_EDIT_GUARD: 'off' },
  })
  assert.equal(r.status, 0)
  assert.equal(r.stdout, '')
})

test('the hook gives no answer for input that is not JSON', () => {
  const r = spawnSync(process.execPath, [HOOK], { input: 'not json', encoding: 'utf8' })
  assert.equal(r.status, 0)
  assert.equal(r.stdout, '')
})
