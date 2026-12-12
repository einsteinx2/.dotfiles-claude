#!/usr/bin/env python3
# A PreToolUse hook for the Bash tool. It refuses a command that changes a file
# with a script, `sed -i`, `perl -pi`, a heredoc, `echo >`, or `printf >`, and a
# script that an interpreter reads on standard input. The reason tells Claude to
# use the Edit and Write tools (rules/bash-tool.md). For each other command the
# hook gives no answer, so the permission rules decide as before.
#
# The hook reads the command text only. It is a guide, not a security boundary:
# a script file that Claude runs by its path is not checked.
#
# install.sh adds the hook to settings.json. To turn the hook off, set
# CLAUDE_BASH_EDIT_GUARD=off in the `env` block of settings.json.
#
# The hook runs before each Bash call, so it imports only what it needs.

import json
import os
import re
import sys

# Private-use characters: a command never holds one, so a token cannot match command text.
OPEN = chr(0xE000)
CLOSE = chr(0xE001)
HEREDOC = chr(0xE002)

RULE = ' See the rule bash-tool.md.'
EDIT_HELP = (
    ' Use the Edit tool: it refuses an old text that is absent or not unique.'
    ' If the file is outside the working directory, call Read on it first.'
    ' For a new file, use the Write tool.' + RULE
)
SCRIPT_HELP = (
    ' To change a file, use the Edit or Write tool.'
    ' For other work, create the script with the Write tool in the scratchpad or the'
    ' temporary directory, and run it by its absolute path.' + RULE
)

# The whitespace and the line ends of JavaScript, so that the rules match the first version.
# In a character class, the "-" makes the range U+2000 to U+200A.
WS = (
    '\t\n\x0b\x0c\r \xa0'
    + chr(0x1680) + chr(0x2000) + '-' + chr(0x200A)
    + chr(0x2028) + chr(0x2029) + chr(0x202F) + chr(0x205F) + chr(0x3000) + chr(0xFEFF)
)
A = re.ASCII

INTERPRETER = re.compile(
    r'(python[\d.]*|node|nodejs|ruby|perl|bash|sh|zsh|deno|bun|php|osascript)\Z', A
)
SHELL = re.compile(r'(bash|sh|zsh)\Z', A)
NODE_FAMILY = re.compile(r'(node|nodejs|deno|bun)\Z', A)
PREFIX = {
    'do', 'then', 'else', 'elif', 'if', 'while', 'until', '!', 'time', 'sudo', 'command', 'exec',
    'nohup', 'env', 'builtin',
}
SCRATCH = re.compile(
    r'(/tmp/|/private/tmp/|/var/folders/|/private/var/folders/|/dev/|\$TMPDIR\b|\$\{TMPDIR\}'
    r'|/[^' + WS + r']*/\.claude/jobs/)',
    A,
)
WRITE_CALL = re.compile(
    r'\bopen[' + WS + r']*\([^)]*,[' + WS + r''']*['"][wax]|\.write_text\(|\.write_bytes\('''
    r'|\.writelines\(|\.write\(|writeFileSync|writeFile\(|appendFile'
    r'|\bos\.(rename|remove|replace)\(|\bshutil\.(copy\w*|move|rmtree)\(',
    A,
)
STD_STREAM = re.compile(r'\b(sys|process)\.(stdout|stderr)(\.buffer)?\.write\(', A)
MAX_INLINE_LINES = 10

HEREDOC_START = re.compile(
    r'''<<(-?)[ \t]*(?:'([^'\n]*)'|"([^"\n]*)"|\\?([A-Za-z_][\w.-]*))''', A
)
TOKEN = re.compile(OPEN + r'(\d+)' + CLOSE, A)
REDIRECT = re.compile(r'(?:^|[^0-9&>])>>?[' + WS + ']*([^' + WS + '<>]+)', A)
SEPARATOR = re.compile(r'&&|\|\||[;|&\n(){}`]')
SPACES = re.compile('[' + WS + ']+')
SPACE = re.compile('[' + WS + ']')
ASSIGNMENT = re.compile(r'[A-Za-z_]\w*=', A)
DIRECTORY = re.compile('^[^\n\r' + chr(0x2028) + chr(0x2029) + ']*/')
EDITOR = re.compile(r'(g?sed|perl)\Z')
SED_IN_PLACE = re.compile(r'-[A-Za-z]*[iI]')
PERL_IN_PLACE = re.compile(r'-[0-9A-Za-z]*i')
PERL_OTHER = re.compile(r'-[MmI]')
SHELL_CODE = re.compile(r'-[a-z]*c\Z')
SHELL_STDIN = re.compile(r'-[a-z]*s[a-z]*\Z')
REDIRECT_WORD = re.compile(r'\d*(>>?|<)', A)
REDIRECT_ONLY = re.compile(r'\d*(>>?|<)\Z', A)

# An option that names the script or the code, so that standard input is data.
SCRIPT_GIVEN = {
    'shell': re.compile(r'-[a-z]*c\Z'),
    'python': re.compile(r'-[A-Za-z]*[cm]'),
    'node': re.compile(r'(-e|--eval|-p|--print)(=|\Z)'),
    'perl': re.compile(r'-[0-9A-Za-z]*[eE]\Z'),
    'ruby': re.compile(r'-[A-Za-z]*e\Z'),
    'php': re.compile(r'-[rf]\Z'),
    'osascript': re.compile(r'-e\Z'),
}
# An option whose value is the next word.
TAKES_VALUE = {
    'shell': re.compile(r'[-+][a-z]*o\Z'),
    'python': re.compile(r'-[WX]\Z'),
    'node': re.compile(
        r'(-r|--require|--import|--loader|--experimental-loader|--input-type|-C|--conditions)\Z'
    ),
    'ruby': re.compile(r'-[Ir]\Z'),
    'osascript': re.compile(r'-[ls]\Z'),
}


def _at(text, i):
    return text[i] if 0 <= i < len(text) else ''


def _utf16_window(text, start, units):
    # The first version cut this window in UTF-16 code units.
    end = start
    used = 0
    n = len(text)
    while end < n:
        size = 2 if ord(text[end]) > 0xFFFF else 1
        if used + size > units:
            break
        used += size
        end += 1
    return text[start:end]


def scan(text):
    """Reads the command as a shell does, far enough to find its programs.

    It puts a token in place of each quoted string and of each heredoc, and it drops each
    heredoc body. So text inside quotes or a heredoc never looks like a program.
    """
    strings = []
    stack = []
    pending = []
    out = ''
    buf = None

    def flush():
        nonlocal out, buf
        if buf is None:
            return
        out += OPEN + str(len(strings)) + CLOSE
        strings.append(buf)
        buf = None

    n = len(text)
    i = 0
    while i < n:
        c = text[i]
        quoted = bool(stack) and stack[-1] == 'dq'
        if c == '\n' and pending:
            pos = i + 1
            for word, strip in pending:
                done = False
                while not done and pos < n:
                    end = text.find('\n', pos)
                    if end == -1:
                        end = n
                    line = text[pos:end]
                    pos = end + 1 if end < n else n
                    done = (line.lstrip('\t') if strip else line) == word
            del pending[:]
            if quoted:
                buf = (buf if buf is not None else '') + '\n'
            else:
                out += '\n'
            i = pos
            continue
        if quoted:
            if buf is None:
                buf = ''
            if c == '\\' and i + 1 < n:
                buf += text[i + 1]
                i += 2
            elif c == '"':
                flush()
                stack.pop()
                i += 1
            elif c == '$' and _at(text, i + 1) == '(':
                flush()
                stack.append('paren')
                out += ' ( '
                i += 2
            else:
                buf += c
                i += 1
            continue
        if c == '\\' and i + 1 < n:
            following = text[i + 1]
            if following != '\n':
                out += 'x'
                # The first version stepped over half of a character outside the BMP.
                if ord(following) > 0xFFFF:
                    out += chr(0xDC00 + ((ord(following) - 0x10000) & 0x3FF))
            i += 2
        elif c == "'":
            end = text.find("'", i + 1)
            stop = n if end == -1 else end
            buf = text[i + 1:stop]
            flush()
            i = stop + 1
        elif c == '"':
            stack.append('dq')
            buf = ''
            i += 1
        elif c == '$' and _at(text, i + 1) == '{':
            # A `${NAME}` is one word, so its braces do not split the command.
            end = text.find('}', i + 2)
            stop = n if end == -1 else end + 1
            buf = text[i:stop]
            flush()
            i = stop
        elif c == '(':
            stack.append('paren')
            out += ' ( '
            i += 1
        elif c == ')':
            if stack and stack[-1] == 'paren':
                stack.pop()
            out += ' ) '
            i += 1
        elif c == '#' and (out == '' or SPACE.match(out[-1])):
            end = text.find('\n', i)
            i = n if end == -1 else end
        elif (
            c == '<'
            and _at(text, i + 1) == '<'
            and _at(text, i - 1) != '<'
            and _at(text, i + 2) != '<'
        ):
            m = HEREDOC_START.match(_utf16_window(text, i, 200))
            if m:
                word = next(g for g in (m.group(2), m.group(3), m.group(4)) if g is not None)
                pending.append((word, m.group(1) == '-'))
                out += ' ' + HEREDOC + ' '
                i += len(m.group(0))
            else:
                out += c
                i += 1
        else:
            out += c
            i += 1
    flush()
    return out, strings


def _resolve(word, strings):
    return TOKEN.sub(lambda m: strings[int(m.group(1))], word)


def _redirect_targets(segment, strings):
    return [_resolve(m.group(1), strings) for m in REDIRECT.finditer(segment)]


def _basename(word):
    return DIRECTORY.sub('', word, count=1)


def _inline_code(name, args, strings):
    if SHELL.match(name):
        def flag(w):
            return SHELL_CODE.match(w) is not None
    elif name.startswith('python'):
        def flag(w):
            return w == '-c'
    elif name in ('node', 'nodejs', 'deno', 'bun'):
        def flag(w):
            return w in ('-e', '--eval', '-p', '--print')
    else:
        return None
    at = next((k for k, w in enumerate(args) if flag(w)), -1)
    if at == -1 or at + 1 >= len(args):
        return None
    return _resolve(args[at + 1], strings)


def _family(name):
    if SHELL.match(name):
        return 'shell'
    if name.startswith('python'):
        return 'python'
    if NODE_FAMILY.match(name):
        return 'node'
    return name


def _stdin_is_script(name, args):
    """Returns True if the interpreter reads its script on standard input.

    No option gives the code, and the first word that is not an option is `-` or absent. A
    script that runs by its path reads a heredoc as data.
    """
    kind = _family(name)
    skip_run = name in ('deno', 'bun')
    given = SCRIPT_GIVEN.get(kind)
    takes_value = TAKES_VALUE.get(kind)
    k = 0
    while k < len(args):
        w = args[k]
        if w == HEREDOC:
            k += 1
            continue
        if REDIRECT_WORD.match(w):
            if REDIRECT_ONLY.match(w):
                k += 1
            k += 1
            continue
        if w == '-':
            return True
        if w == '--':
            return k + 1 >= len(args) or args[k + 1] == '-' or args[k + 1] == HEREDOC
        if w.startswith('-') or w.startswith('+'):
            if given is not None and given.match(w):
                return False
            if kind == 'shell' and SHELL_STDIN.match(w):
                return True
            if takes_value is not None and takes_value.match(w):
                k += 1
            k += 1
            continue
        if skip_run and w == 'run':
            skip_run = False
            k += 1
            continue
        return False
    return True


def _check_program(words, strings, depth):
    name = _basename(_resolve(words[0], strings))
    args = words[1:]
    heredoc = HEREDOC in args

    if name in ('xargs', 'find'):
        at = next((k for k, w in enumerate(args) if EDITOR.match(_basename(w))), -1)
        return None if at == -1 else _check_program(args[at:], strings, depth)
    if name in ('sed', 'gsed'):
        # The BSD sed of macOS also edits in place with `-I`.
        if any(SED_IN_PLACE.match(w) or w.startswith('--in-place') for w in args):
            return 'Do not change a file with `%s -i` in a Bash command.%s' % (name, EDIT_HELP)
        return None
    if name in ('awk', 'gawk'):
        at = args.index('-i') if '-i' in args else -1
        if at != -1 and _at(args, at + 1) == 'inplace':
            return 'Do not change a file with `%s -i inplace` in a Bash command.%s' % (
                name,
                EDIT_HELP,
            )
        return None
    if name == 'perl' and any(
        PERL_IN_PLACE.match(w) and not PERL_OTHER.match(w) for w in args
    ):
        return 'Do not change a file with `perl -i` in a Bash command.' + EDIT_HELP
    if INTERPRETER.match(name):
        if heredoc and _stdin_is_script(name, args):
            return 'Do not give `%s` a script on standard input (a heredoc).%s' % (
                name,
                SCRIPT_HELP,
            )
        code = _inline_code(name, args, strings)
        if code is None:
            return None
        if SHELL.match(name):
            return check(code, depth + 1) if depth < 3 else None
        if WRITE_CALL.search(STD_STREAM.sub('', code)):
            return 'Do not change a file with an inline `%s` script.%s' % (name, EDIT_HELP)
        if len(code.split('\n')) > MAX_INLINE_LINES:
            return 'Do not put a long `%s` script in a Bash command.%s' % (name, SCRIPT_HELP)
        return None
    segment = ' '.join(words)
    if name == 'cat' and heredoc:
        if any(not t.startswith('/dev/') for t in _redirect_targets(segment, strings)):
            return 'Do not create a file with `cat > file <<EOF`. Use the Write tool.' + RULE
        return None
    if name == 'tee' and heredoc:
        if any(
            w != HEREDOC and not w.startswith('-') and not w.startswith('>') for w in args
        ):
            return 'Do not create a file with `tee file <<EOF`. Use the Write tool.' + RULE
        return None
    if name in ('echo', 'printf'):
        if any(not SCRATCH.match(t) for t in _redirect_targets(segment, strings)):
            return (
                'Do not write a file with `%s >` in a Bash command.%s' % (name, EDIT_HELP)
                + ' A log line can go to a literal path in the scratchpad or the temporary'
                ' directory.'
            )
    return None


def check(command, depth=0):
    """Returns the reason to refuse the command, or None if the hook has no objection."""
    masked, strings = scan(command)
    for segment in SEPARATOR.split(masked.replace('>|', '>')):
        words = [w for w in SPACES.split(segment) if w]
        while words and (words[0] in PREFIX or ASSIGNMENT.match(words[0])):
            words.pop(0)
        if not words:
            continue
        reason = _check_program(words, strings, depth)
        if reason:
            return reason
    return None


def _reject_constant(name):
    raise ValueError('not JSON: ' + name)


def main():
    if os.environ.get('CLAUDE_BASH_EDIT_GUARD') == 'off':
        return
    text = sys.stdin.buffer.read().decode('utf-8', 'replace')
    # JSON.parse reads each number as a float and refuses NaN and Infinity.
    event = json.loads(text, parse_int=float, parse_constant=_reject_constant)
    if not isinstance(event, dict):
        return
    tool_input = event.get('tool_input')
    command = tool_input.get('command') if isinstance(tool_input, dict) else None
    if event.get('tool_name') != 'Bash' or not isinstance(command, str):
        return
    reason = check(command)
    if not reason:
        return
    answer = {
        'hookSpecificOutput': {
            'hookEventName': 'PreToolUse',
            'permissionDecision': 'deny',
            'permissionDecisionReason': reason,
        },
    }
    sys.stdout.write(json.dumps(answer, ensure_ascii=False, separators=(',', ':')) + '\n')
    sys.stdout.flush()


if __name__ == '__main__':
    # An error gives no answer: the permission rules then decide, as with no hook.
    try:
        main()
    except Exception:
        pass
