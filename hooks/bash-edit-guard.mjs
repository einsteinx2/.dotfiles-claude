#!/usr/bin/env node
// A PreToolUse hook for the Bash tool. It refuses a command that changes a file
// with a script, `sed -i`, `perl -pi`, a heredoc, `echo >`, or `printf >`, and a
// script that an interpreter reads on standard input. The reason tells Claude to
// use the Edit and Write tools (rules/bash-tool.md). For each other command the
// hook gives no answer, so the permission rules decide as before.
//
// The hook reads the command text only. It is a guide, not a security boundary:
// a script file that Claude runs by its path is not checked.
//
// install.sh adds the hook to settings.json. To turn the hook off, set
// CLAUDE_BASH_EDIT_GUARD=off in the `env` block of settings.json.

import { realpathSync } from 'node:fs'
import { fileURLToPath } from 'node:url'

// Private-use characters: a command never holds one, so a token cannot match command text.
const OPEN = String.fromCharCode(0xe000)
const CLOSE = String.fromCharCode(0xe001)
const HEREDOC = String.fromCharCode(0xe002)

const RULE = ' See the rule bash-tool.md.'
const EDIT_HELP =
  ' Use the Edit tool: it refuses an old text that is absent or not unique.' +
  ' If the file is outside the working directory, call Read on it first.' +
  ' For a new file, use the Write tool.' +
  RULE
const SCRIPT_HELP =
  ' To change a file, use the Edit or Write tool.' +
  ' For other work, create the script with the Write tool in the scratchpad or the' +
  ' temporary directory, and run it by its absolute path.' +
  RULE

const INTERPRETER = /^(python[\d.]*|node|nodejs|ruby|perl|bash|sh|zsh|deno|bun|php|osascript)$/
const SHELL = /^(bash|sh|zsh)$/
const PREFIX = new Set([
  'do', 'then', 'else', 'elif', 'if', 'while', 'until', '!', 'time', 'sudo', 'command', 'exec',
  'nohup', 'env', 'builtin',
])
const SCRATCH =
  /^(\/tmp\/|\/private\/tmp\/|\/var\/folders\/|\/private\/var\/folders\/|\/dev\/|\$TMPDIR\b|\$\{TMPDIR\}|\/\S*\/\.claude\/jobs\/)/
const WRITE_CALL =
  /\bopen\s*\([^)]*,\s*['"][wax]|\.write_text\(|\.write_bytes\(|\.writelines\(|\.write\(|writeFileSync|writeFile\(|appendFile|\bos\.(rename|remove|replace)\(|\bshutil\.(copy\w*|move|rmtree)\(/
const STD_STREAM = /\b(sys|process)\.(stdout|stderr)(\.buffer)?\.write\(/g
const MAX_INLINE_LINES = 10

/**
 * Reads the command as a shell does, far enough to find its programs. It puts a
 * token in place of each quoted string and of each heredoc, and it drops each
 * heredoc body. So text inside quotes or a heredoc never looks like a program.
 */
export function scan(text) {
  const strings = []
  const stack = []
  const pending = []
  let out = ''
  let buf = null
  const top = () => stack[stack.length - 1]
  const flush = () => {
    if (buf === null) return
    out += OPEN + strings.length + CLOSE
    strings.push(buf)
    buf = null
  }
  const n = text.length
  let i = 0
  while (i < n) {
    const c = text[i]
    const quoted = top() === 'dq'
    if (c === '\n' && pending.length > 0) {
      let pos = i + 1
      for (const h of pending) {
        let done = false
        while (!done && pos < n) {
          let end = text.indexOf('\n', pos)
          if (end === -1) end = n
          const line = text.slice(pos, end)
          pos = end < n ? end + 1 : n
          done = (h.strip ? line.replace(/^\t+/, '') : line) === h.word
        }
      }
      pending.length = 0
      if (quoted) buf = (buf ?? '') + '\n'
      else out += '\n'
      i = pos
      continue
    }
    if (quoted) {
      buf ??= ''
      if (c === '\\' && i + 1 < n) {
        buf += text[i + 1]
        i += 2
      } else if (c === '"') {
        flush()
        stack.pop()
        i += 1
      } else if (c === '$' && text[i + 1] === '(') {
        flush()
        stack.push('paren')
        out += ' ( '
        i += 2
      } else {
        buf += c
        i += 1
      }
      continue
    }
    if (c === '\\' && i + 1 < n) {
      if (text[i + 1] !== '\n') out += 'x'
      i += 2
    } else if (c === "'") {
      const end = text.indexOf("'", i + 1)
      const stop = end === -1 ? n : end
      buf = text.slice(i + 1, stop)
      flush()
      i = stop + 1
    } else if (c === '"') {
      stack.push('dq')
      buf = ''
      i += 1
    } else if (c === '$' && text[i + 1] === '{') {
      // A `${NAME}` is one word, so its braces do not split the command.
      const end = text.indexOf('}', i + 2)
      const stop = end === -1 ? n : end + 1
      buf = text.slice(i, stop)
      flush()
      i = stop
    } else if (c === '(') {
      stack.push('paren')
      out += ' ( '
      i += 1
    } else if (c === ')') {
      if (top() === 'paren') stack.pop()
      out += ' ) '
      i += 1
    } else if (c === '#' && (out === '' || /\s$/.test(out))) {
      const end = text.indexOf('\n', i)
      i = end === -1 ? n : end
    } else if (c === '<' && text[i + 1] === '<' && text[i - 1] !== '<' && text[i + 2] !== '<') {
      const m = /^<<(-?)[ \t]*(?:'([^'\n]*)'|"([^"\n]*)"|\\?([A-Za-z_][\w.-]*))/.exec(
        text.slice(i, i + 200),
      )
      if (m) {
        pending.push({ word: m[2] ?? m[3] ?? m[4], strip: m[1] === '-' })
        out += ` ${HEREDOC} `
        i += m[0].length
      } else {
        out += c
        i += 1
      }
    } else {
      out += c
      i += 1
    }
  }
  flush()
  return { masked: out, strings }
}

function resolve(word, strings) {
  return word.replace(new RegExp(`${OPEN}(\\d+)${CLOSE}`, 'g'), (_, k) => strings[Number(k)])
}

function redirectTargets(segment, strings) {
  const targets = []
  const re = /(?:^|[^0-9&>])>>?\s*([^\s<>]+)/g
  for (let m = re.exec(segment); m; m = re.exec(segment)) {
    targets.push(resolve(m[1], strings))
  }
  return targets
}

function inlineCode(name, args, strings) {
  let flag
  if (SHELL.test(name)) flag = (w) => /^-[a-z]*c$/.test(w)
  else if (name.startsWith('python')) flag = (w) => w === '-c'
  else if (name === 'node' || name === 'nodejs' || name === 'deno' || name === 'bun') {
    flag = (w) => w === '-e' || w === '--eval' || w === '-p' || w === '--print'
  } else return null
  const at = args.findIndex(flag)
  if (at === -1 || at + 1 >= args.length) return null
  return resolve(args[at + 1], strings)
}

function family(name) {
  if (SHELL.test(name)) return 'shell'
  if (name.startsWith('python')) return 'python'
  if (/^(node|nodejs|deno|bun)$/.test(name)) return 'node'
  return name
}

// An option that names the script or the code, so that standard input is data.
const SCRIPT_GIVEN = {
  shell: /^-[a-z]*c$/,
  python: /^-[A-Za-z]*[cm]/,
  node: /^(-e|--eval|-p|--print)(=|$)/,
  perl: /^-[0-9A-Za-z]*[eE]$/,
  ruby: /^-[A-Za-z]*e$/,
  php: /^-[rf]$/,
  osascript: /^-e$/,
}
// An option whose value is the next word.
const TAKES_VALUE = {
  shell: /^[-+][a-z]*o$/,
  python: /^-[WX]$/,
  node: /^(-r|--require|--import|--loader|--experimental-loader|--input-type|-C|--conditions)$/,
  ruby: /^-[Ir]$/,
  osascript: /^-[ls]$/,
}

/**
 * Returns true if the interpreter reads its script on standard input: no option gives the
 * code, and the first word that is not an option is `-` or absent. A script that runs by
 * its path reads a heredoc as data.
 */
function stdinIsScript(name, args) {
  const kind = family(name)
  let skipRun = name === 'deno' || name === 'bun'
  for (let k = 0; k < args.length; k++) {
    const w = args[k]
    if (w === HEREDOC) continue
    if (/^\d*(>>?|<)/.test(w)) {
      if (/^\d*(>>?|<)$/.test(w)) k += 1
      continue
    }
    if (w === '-') return true
    if (w === '--') return k + 1 >= args.length || args[k + 1] === '-' || args[k + 1] === HEREDOC
    if (w.startsWith('-') || w.startsWith('+')) {
      if (SCRIPT_GIVEN[kind]?.test(w)) return false
      if (kind === 'shell' && /^-[a-z]*s[a-z]*$/.test(w)) return true
      if (TAKES_VALUE[kind]?.test(w)) k += 1
      continue
    }
    if (skipRun && w === 'run') {
      skipRun = false
      continue
    }
    return false
  }
  return true
}

function checkProgram(words, strings, depth) {
  const name = resolve(words[0], strings).replace(/^.*\//, '')
  const args = words.slice(1)
  const heredoc = args.includes(HEREDOC)

  if (name === 'xargs' || name === 'find') {
    const at = args.findIndex((w) => /^(g?sed|perl)$/.test(w.replace(/^.*\//, '')))
    return at === -1 ? null : checkProgram(args.slice(at), strings, depth)
  }
  if (name === 'sed' || name === 'gsed') {
    // The BSD sed of macOS also edits in place with `-I`.
    if (args.some((w) => /^-[A-Za-z]*[iI]/.test(w) || w.startsWith('--in-place'))) {
      return `Do not change a file with \`${name} -i\` in a Bash command.${EDIT_HELP}`
    }
    return null
  }
  if (name === 'awk' || name === 'gawk') {
    const at = args.indexOf('-i')
    if (at !== -1 && args[at + 1] === 'inplace') {
      return `Do not change a file with \`${name} -i inplace\` in a Bash command.${EDIT_HELP}`
    }
    return null
  }
  if (name === 'perl' && args.some((w) => /^-[0-9A-Za-z]*i/.test(w) && !/^-[MmI]/.test(w))) {
    return `Do not change a file with \`perl -i\` in a Bash command.${EDIT_HELP}`
  }
  if (INTERPRETER.test(name)) {
    if (heredoc && stdinIsScript(name, args)) {
      return `Do not give \`${name}\` a script on standard input (a heredoc).${SCRIPT_HELP}`
    }
    const code = inlineCode(name, args, strings)
    if (code === null) return null
    if (SHELL.test(name)) return depth < 3 ? check(code, depth + 1) : null
    if (WRITE_CALL.test(code.replace(STD_STREAM, ''))) {
      return `Do not change a file with an inline \`${name}\` script.${EDIT_HELP}`
    }
    if (code.split('\n').length > MAX_INLINE_LINES) {
      return `Do not put a long \`${name}\` script in a Bash command.${SCRIPT_HELP}`
    }
    return null
  }
  const segment = words.join(' ')
  if (name === 'cat' && heredoc) {
    if (redirectTargets(segment, strings).some((t) => !t.startsWith('/dev/'))) {
      return `Do not create a file with \`cat > file <<EOF\`. Use the Write tool.${RULE}`
    }
    return null
  }
  if (name === 'tee' && heredoc) {
    if (args.some((w) => w !== HEREDOC && !w.startsWith('-') && !w.startsWith('>'))) {
      return `Do not create a file with \`tee file <<EOF\`. Use the Write tool.${RULE}`
    }
    return null
  }
  if (name === 'echo' || name === 'printf') {
    if (redirectTargets(segment, strings).some((t) => !SCRATCH.test(t))) {
      return (
        `Do not write a file with \`${name} >\` in a Bash command.${EDIT_HELP}` +
        ' A log line can go to a literal path in the scratchpad or the temporary directory.'
      )
    }
  }
  return null
}

/** Returns the reason to refuse the command, or null if the hook has no objection. */
export function check(command, depth = 0) {
  const { masked, strings } = scan(command)
  const segments = masked.replace(/>\|/g, '>').split(/&&|\|\||[;|&\n(){}`]/)
  for (const segment of segments) {
    const words = segment.trim().split(/\s+/).filter(Boolean)
    while (words.length > 0 && (PREFIX.has(words[0]) || /^[A-Za-z_]\w*=/.test(words[0]))) {
      words.shift()
    }
    if (words.length === 0) continue
    const reason = checkProgram(words, strings, depth)
    if (reason) return reason
  }
  return null
}

async function main() {
  if (process.env.CLAUDE_BASH_EDIT_GUARD === 'off') return
  let input = ''
  for await (const chunk of process.stdin) input += chunk
  const event = JSON.parse(input)
  const command = event?.tool_input?.command
  if (event?.tool_name !== 'Bash' || typeof command !== 'string') return
  const reason = check(command)
  if (!reason) return
  process.stdout.write(
    JSON.stringify({
      hookSpecificOutput: {
        hookEventName: 'PreToolUse',
        permissionDecision: 'deny',
        permissionDecisionReason: reason,
      },
    }) + '\n',
  )
}

function isMain() {
  try {
    return realpathSync(process.argv[1]) === realpathSync(fileURLToPath(import.meta.url))
  } catch {
    return false
  }
}

if (isMain()) {
  // An error gives no answer: the permission rules then decide, as with no hook.
  main().catch(() => {})
}
