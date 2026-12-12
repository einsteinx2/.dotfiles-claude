import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import {
  existsSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  readlinkSync,
  statSync,
  symlinkSync,
  writeFileSync,
} from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { test } from 'node:test'
import { fileURLToPath } from 'node:url'

import { apply, hookCommand } from './settings-hook.mjs'

const TOOL = fileURLToPath(new URL('./settings-hook.mjs', import.meta.url))
const GUARD = '/home/me/.dotfiles-claude/hooks/bash-edit-guard.mjs'
const COMMAND = hookCommand(GUARD)
const ENTRY = { matcher: 'Bash', hooks: [{ type: 'command', command: COMMAND, timeout: 10 }] }
const OTHER = { matcher: '*', hooks: [{ type: 'command', command: 'other-hook.sh', timeout: 10 }] }

function scratch() {
  return mkdtempSync(join(tmpdir(), 'settings-hook-'))
}

function run(...args) {
  return spawnSync(process.execPath, [TOOL, ...args], { encoding: 'utf8' })
}

test('add puts the entry in empty settings', () => {
  const r = apply({}, 'add', COMMAND)
  assert.equal(r.state, 'added')
  assert.deepEqual(r.settings, { hooks: { PreToolUse: [ENTRY] } })
})

test('add keeps each other key, each other hook, and the order', () => {
  const before = { env: { A: '1' }, hooks: { Stop: [OTHER], PreToolUse: [OTHER] }, model: 'x' }
  const r = apply(before, 'add', COMMAND)
  assert.equal(r.state, 'added')
  assert.deepEqual(Object.keys(r.settings), ['env', 'hooks', 'model'])
  assert.deepEqual(r.settings.hooks, { Stop: [OTHER], PreToolUse: [OTHER, ENTRY] })
  assert.deepEqual(before.hooks.PreToolUse, [OTHER])
})

test('add changes nothing when the entry is there', () => {
  const before = { hooks: { PreToolUse: [ENTRY, OTHER] } }
  const r = apply(before, 'add', COMMAND)
  assert.equal(r.state, 'unchanged')
  assert.equal(r.settings, before)
})

test('add replaces the entry of a clone at another path', () => {
  const old = { matcher: 'Bash', hooks: [{ type: 'command', command: hookCommand('/old/hooks/bash-edit-guard.mjs') }] }
  const r = apply({ hooks: { PreToolUse: [old, OTHER] } }, 'add', COMMAND)
  assert.equal(r.state, 'updated')
  assert.deepEqual(r.settings.hooks.PreToolUse, [OTHER, ENTRY])
})

test('add takes the guard out of an entry that it shares with another hook', () => {
  const shared = { matcher: '*', hooks: [OTHER.hooks[0], ENTRY.hooks[0]] }
  const r = apply({ hooks: { PreToolUse: [shared] } }, 'add', COMMAND)
  assert.equal(r.state, 'updated')
  assert.deepEqual(r.settings.hooks.PreToolUse, [OTHER, ENTRY])
})

test('remove takes out the entry and the empty keys', () => {
  const r = apply({ model: 'x', hooks: { PreToolUse: [ENTRY] } }, 'remove', COMMAND)
  assert.equal(r.state, 'removed')
  assert.deepEqual(r.settings, { model: 'x' })
})

test('remove keeps each other hook', () => {
  const r = apply({ hooks: { PreToolUse: [OTHER, ENTRY], Stop: [OTHER] } }, 'remove', COMMAND)
  assert.deepEqual(r.settings.hooks, { PreToolUse: [OTHER], Stop: [OTHER] })
})

test('remove keeps the entry of a clone at another path', () => {
  const old = { matcher: 'Bash', hooks: [{ type: 'command', command: hookCommand('/old/hooks/bash-edit-guard.mjs') }] }
  const before = { hooks: { PreToolUse: [old] } }
  assert.equal(apply(before, 'remove', COMMAND).state, 'unchanged')
})

test('a key of an unexpected type is an error', () => {
  assert.throws(() => apply([], 'add', COMMAND))
  assert.throws(() => apply({ hooks: [] }, 'add', COMMAND))
  assert.throws(() => apply({ hooks: { PreToolUse: {} } }, 'add', COMMAND))
})

test('a path that a shell cannot quote is an error', () => {
  assert.throws(() => hookCommand('/home/$USER/hooks/bash-edit-guard.mjs'))
  assert.throws(() => hookCommand('/home/a"b/hooks/bash-edit-guard.mjs'))
})

test('the tool creates settings.json when it is absent', () => {
  const dir = scratch()
  const file = join(dir, 'settings.json')
  const r = run('add', file, GUARD, join(dir, 'backup'))
  assert.equal(r.status, 0)
  assert.match(r.stdout, /^added +the hook/)
  assert.deepEqual(JSON.parse(readFileSync(file, 'utf8')), { hooks: { PreToolUse: [ENTRY] } })
  assert.equal(existsSync(join(dir, 'backup')), false)
})

test('the tool backs up the file, keeps its format and mode, and is idempotent', () => {
  const dir = scratch()
  const file = join(dir, 'settings.json')
  const before = '{\n    "model": "x",\n    "env": {\n        "A": "1"\n    }\n}\n'
  writeFileSync(file, before, { mode: 0o600 })
  const first = run('add', file, GUARD, join(dir, 'backup'))
  assert.equal(first.status, 0)
  assert.match(first.stdout, /backed up/)
  assert.equal(readFileSync(join(dir, 'backup', 'settings.json'), 'utf8'), before)
  const after = readFileSync(file, 'utf8')
  assert.ok(after.startsWith('{\n    "model": "x",\n    "env": {\n        "A": "1"\n    },\n    "hooks"'))
  assert.ok(after.endsWith('}\n'))
  assert.equal(statSync(file).mode & 0o777, 0o600)

  const second = run('add', file, GUARD, join(dir, 'backup2'))
  assert.equal(second.status, 0)
  assert.equal(second.stdout, '')
  assert.equal(readFileSync(file, 'utf8'), after)
  assert.equal(existsSync(join(dir, 'backup2')), false)

  const removed = run('remove', file, GUARD, join(dir, 'backup3'))
  assert.equal(removed.status, 0)
  assert.match(removed.stdout, /removed +the hook/)
  assert.equal(readFileSync(file, 'utf8'), before)
})

test('the tool changes nothing in a file that is not valid JSON', () => {
  const dir = scratch()
  const file = join(dir, 'settings.json')
  writeFileSync(file, '{ // a comment\n}\n')
  const r = run('add', file, GUARD, join(dir, 'backup'))
  assert.equal(r.status, 1)
  assert.match(r.stderr, /not valid JSON/)
  assert.equal(readFileSync(file, 'utf8'), '{ // a comment\n}\n')
})

test('the tool writes through a link', () => {
  const dir = scratch()
  mkdirSync(join(dir, 'real'))
  const real = join(dir, 'real', 'settings.json')
  const link = join(dir, 'settings.json')
  writeFileSync(real, '{}\n')
  symlinkSync(real, link)
  assert.equal(run('add', link, GUARD, join(dir, 'backup')).status, 0)
  assert.equal(readlinkSync(link), real)
  assert.deepEqual(JSON.parse(readFileSync(real, 'utf8')), { hooks: { PreToolUse: [ENTRY] } })
})

test('the tool gives a new file a mode that only the owner can read', () => {
  const dir = scratch()
  const file = join(dir, 'settings.json')
  assert.equal(run('add', file, GUARD).status, 0)
  assert.equal(statSync(file).mode & 0o077, 0)
})

test('the tool reads an empty file as empty settings', () => {
  const dir = scratch()
  const file = join(dir, 'settings.json')
  writeFileSync(file, '')
  assert.equal(run('add', file, GUARD, join(dir, 'backup')).status, 0)
  assert.deepEqual(JSON.parse(readFileSync(file, 'utf8')), { hooks: { PreToolUse: [ENTRY] } })
})

test('the tool changes nothing in a read-only file', () => {
  const dir = scratch()
  const file = join(dir, 'settings.json')
  writeFileSync(file, '{}\n', { mode: 0o444 })
  const r = run('add', file, GUARD, join(dir, 'backup'))
  assert.equal(r.status, 1)
  assert.match(r.stderr, /read-only/)
  assert.equal(readFileSync(file, 'utf8'), '{}\n')
  assert.equal(statSync(file).mode & 0o777, 0o444)
  assert.equal(existsSync(join(dir, 'backup')), false)
})

test('the tool keeps a link to a file that does not exist', () => {
  const dir = scratch()
  const link = join(dir, 'settings.json')
  symlinkSync(join(dir, 'missing.json'), link)
  const r = run('add', link, GUARD, join(dir, 'backup'))
  assert.equal(r.status, 1)
  assert.match(r.stderr, /does not exist/)
  assert.equal(readlinkSync(link), join(dir, 'missing.json'))
})

test('remove does nothing when settings.json is absent', () => {
  const dir = scratch()
  const r = run('remove', join(dir, 'settings.json'), GUARD)
  assert.equal(r.status, 0)
  assert.equal(existsSync(join(dir, 'settings.json')), false)
})
