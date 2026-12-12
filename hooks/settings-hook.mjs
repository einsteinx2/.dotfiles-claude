#!/usr/bin/env node
// Adds or removes the entry of hooks/bash-edit-guard.mjs in a Claude Code
// settings.json. install.sh calls it, because bash cannot edit JSON safely.
//
// Usage: settings-hook.mjs add|remove <settings.json> <guard path> [<backup folder>]
//
// It changes only the one entry. It keeps each other key and its order. Before
// the first change of a file, it copies the file to the backup folder. If the
// file is not valid JSON, is read-only, or a key has an unexpected type, it
// changes nothing and exits with status 1.

import {
  accessSync,
  chmodSync,
  constants,
  copyFileSync,
  existsSync,
  lstatSync,
  mkdirSync,
  readFileSync,
  realpathSync,
  renameSync,
  rmSync,
  statSync,
  writeFileSync,
} from 'node:fs'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'

const MARK = 'hooks/bash-edit-guard.mjs'

export function hookCommand(guardPath) {
  if (/["$`\\\n]/.test(guardPath)) {
    throw new Error(`the path ${guardPath} holds a character that a shell command cannot quote`)
  }
  return `node "${guardPath}"`
}

function isObject(value) {
  return typeof value === 'object' && value !== null && !Array.isArray(value)
}

function isGuard(hook) {
  return isObject(hook) && typeof hook.command === 'string' && hook.command.includes(MARK)
}

/**
 * Returns the new settings and a state: `added`, `updated`, `removed`, or
 * `unchanged`. `add` replaces an entry of the guard at any path, so a moved
 * clone gets the new path. `remove` takes out only the entry of this clone.
 */
export function apply(settings, action, command) {
  if (!isObject(settings)) throw new Error('the file does not hold a JSON object')
  const hooks = settings.hooks
  if (hooks !== undefined && !isObject(hooks)) throw new Error('"hooks" is not an object')
  const list = hooks?.PreToolUse
  if (list !== undefined && !Array.isArray(list)) {
    throw new Error('"hooks.PreToolUse" is not a list')
  }
  const entries = list ?? []
  const ours = (hook) => (action === 'add' ? isGuard(hook) : hook?.command === command)
  const found = entries.filter((e) => isObject(e) && Array.isArray(e.hooks) && e.hooks.some(ours))

  if (action === 'add' && found.length === 1) {
    const [entry] = found
    if (entry.matcher === 'Bash' && entry.hooks.filter(ours).every((h) => h.command === command)) {
      return { settings, state: 'unchanged' }
    }
  }
  if (action === 'remove' && found.length === 0) return { settings, state: 'unchanged' }

  const kept = []
  for (const entry of entries) {
    if (!found.includes(entry)) {
      kept.push(entry)
      continue
    }
    const rest = entry.hooks.filter((h) => !ours(h))
    if (rest.length > 0) kept.push({ ...entry, hooks: rest })
  }
  if (action === 'add') {
    kept.push({ matcher: 'Bash', hooks: [{ type: 'command', command, timeout: 10 }] })
  }

  const next = { ...settings }
  const nextHooks = { ...(hooks ?? {}) }
  if (kept.length > 0) nextHooks.PreToolUse = kept
  else delete nextHooks.PreToolUse
  if (Object.keys(nextHooks).length > 0) next.hooks = nextHooks
  else delete next.hooks

  if (action === 'remove') return { settings: next, state: 'removed' }
  return { settings: next, state: found.length > 0 ? 'updated' : 'added' }
}

function isLink(path) {
  try {
    return lstatSync(path).isSymbolicLink()
  } catch {
    return false
  }
}

function run(action, settingsPath, guardPath, backupDir) {
  const command = hookCommand(guardPath)
  const exists = existsSync(settingsPath)
  // A new file in place of the link would lose the link.
  if (!exists && isLink(settingsPath)) {
    throw new Error(`${settingsPath} is a link to a file that does not exist`)
  }
  if (!exists && action === 'remove') return
  // Write through a link, so that a settings.json in another folder stays a link.
  const target = exists ? realpathSync(settingsPath) : settingsPath
  const text = exists ? readFileSync(target, 'utf8') : ''
  let parsed
  try {
    parsed = text.trim() === '' ? {} : JSON.parse(text)
  } catch {
    throw new Error(`${settingsPath} is not valid JSON`)
  }
  const { settings, state } = apply(parsed, action, command)
  if (state === 'unchanged') return

  if (exists) {
    try {
      accessSync(target, constants.W_OK)
    } catch {
      throw new Error(`${settingsPath} is read-only`)
    }
  }
  if (exists && backupDir) {
    mkdirSync(backupDir, { recursive: true, mode: 0o700 })
    const backup = join(backupDir, 'settings.json')
    if (!existsSync(backup)) {
      copyFileSync(target, backup)
      console.log(`backed up  settings.json -> ${backup}`)
    }
  }
  const indent = /^([ \t]+)"/m.exec(text)?.[1] ?? '  '
  const newline = text.trim() === '' || text.endsWith('\n') ? '\n' : ''
  const temp = join(dirname(target), `.settings.json.dotfiles-claude.${process.pid}`)
  rmSync(temp, { force: true })
  try {
    // The file can hold secrets: no other user can read the copy.
    writeFileSync(temp, JSON.stringify(settings, null, indent) + newline, { flag: 'wx', mode: 0o600 })
    if (exists) chmodSync(temp, statSync(target).mode & 0o777)
    renameSync(temp, target)
  } catch (error) {
    rmSync(temp, { force: true })
    throw error
  }

  const what = 'the hook for file edits in Bash'
  if (state === 'removed') console.log(`removed    ${what} from settings.json`)
  else console.log(`${state.padEnd(10)} ${what} ${state === 'added' ? 'to' : 'in'} settings.json`)
}

function isMain() {
  try {
    return realpathSync(process.argv[1]) === realpathSync(fileURLToPath(import.meta.url))
  } catch {
    return false
  }
}

if (isMain()) {
  const [action, settingsPath, guardPath, backupDir] = process.argv.slice(2)
  if ((action !== 'add' && action !== 'remove') || !settingsPath || !guardPath) {
    console.error('usage: settings-hook.mjs add|remove <settings.json> <guard path> [<backup folder>]')
    process.exit(2)
  }
  try {
    run(action, settingsPath, guardPath, backupDir)
  } catch (error) {
    console.error(`hook       not changed (${error.message})`)
    process.exit(1)
  }
}
