#!/usr/bin/env python3
# Adds or removes the entry of one hook of this repo (the table HOOKS) in a Claude Code
# settings.json. install.sh calls it, because bash cannot edit JSON safely.
#
# Usage: settings-hook.py add|remove <settings.json> <hook path> [<backup folder>]
#
# It changes only the one entry. It keeps each other key and its order. Before
# the first change of a file, it copies the file to the backup folder. If the
# file is not valid JSON, is read-only, or a key has an unexpected type, also the
# key of another hook of HOOKS, it changes nothing and exits with status 1.

import json
import os
import re
import shutil
import sys

# The key is the file name of the hook. `names` holds each name that the hook had: the first version
# of the guard was hooks/bash-edit-guard.mjs. A hook of another name, for example a
# hooks/bash-edit-guard.sh of the user, is not ours.
HOOKS = {
    'bash-edit-guard.py': {
        'names': ('bash-edit-guard.py', 'bash-edit-guard.mjs'),
        'event': 'PreToolUse',
        'matcher': 'Bash',
        'what': 'the hook for file edits in Bash',
    },
    'skill-size.py': {
        'names': ('skill-size.py',),
        'event': 'PostToolUse',
        'matcher': 'Edit|Write',
        'what': 'the hook for the size of a skill',
    },
    'empty-result.py': {
        'names': ('empty-result.py',),
        'event': 'PostToolUse',
        'matcher': 'Bash',
        'what': 'the hook for empty results',
    },
}
USAGE = 'usage: settings-hook.py add|remove <settings.json> <hook path> [<backup folder>]'

# The whitespace that String.prototype.trim removes.
JS_SPACE = '\t\n\x0b\x0c\r \xa0' + ''.join(
    chr(c) for c in [0x1680] + list(range(0x2000, 0x200B)) + [0x2028, 0x2029, 0x202F, 0x205F]
    + [0x3000, 0xFEFF]
)
INDENT = re.compile('(?:\\A|(?<=[\n\r' + chr(0x2028) + chr(0x2029) + ']))([ \t]+)"')
LONE_SURROGATE = re.compile('[\ud800-\udfff]')


def hook_command(guard_path):
    if any(c in '"$`\\\n' for c in guard_path):
        raise ValueError(
            'the path %s holds a character that a shell command cannot quote' % guard_path
        )
    return 'python3 "%s"' % guard_path


def spec_of(hook_path):
    spec = HOOKS.get(os.path.basename(hook_path))
    if spec is None:
        raise ValueError('%s is not a hook of this repo' % hook_path)
    return spec


def _is_object(value):
    return isinstance(value, dict)


def _command_of(hook):
    if not _is_object(hook):
        return None
    command = hook.get('command')
    return command if isinstance(command, str) else None


_MISSING = object()


def apply(settings, action, guard_path):
    """Returns the new settings and a state: `added`, `updated`, `removed`, or `unchanged`.

    `add` replaces an entry of the hook at any path and of each of its names, so a moved clone and
    an entry of the first version get the new entry. `remove` takes out only the entries of this
    clone. Only a command that this script wrote is ours: a command that the user changed stays.
    """
    command = hook_command(guard_path)
    spec = spec_of(guard_path)
    event = spec['event']
    if not _is_object(settings):
        raise ValueError('the file does not hold a JSON object')
    hooks = settings.get('hooks', _MISSING)
    if hooks is not _MISSING and not _is_object(hooks):
        raise ValueError('"hooks" is not an object')
    # install.sh runs the script one time for each hook, so a wrong type must stop each of the runs.
    for name in sorted({s['event'] for s in HOOKS.values()}):
        if hooks is not _MISSING and not isinstance(hooks.get(name, []), list):
            raise ValueError('"hooks.%s" is not a list' % name)
    entries = [] if hooks is _MISSING else hooks.get(event, [])
    # install.sh writes absolute paths only: a relative path or one with a variable is the user's.
    folder = '/(?:[^"$]*/)?hooks' if action == 'add' else re.escape(os.path.dirname(guard_path))
    own_command = re.compile('|'.join(
        '%s "%s/%s"' % ('node' if name.endswith('.mjs') else 'python3', folder, re.escape(name))
        for name in spec['names']
    ))

    def ours(hook):
        text = _command_of(hook)
        return text is not None and (text == command or own_command.fullmatch(text) is not None)

    found = [
        e
        for e in entries
        if _is_object(e) and isinstance(e.get('hooks'), list) and any(ours(h) for h in e['hooks'])
    ]

    if action == 'add' and len(found) == 1:
        entry = found[0]
        if entry.get('matcher') == spec['matcher'] and all(
            _command_of(h) == command for h in entry['hooks'] if ours(h)
        ):
            return settings, 'unchanged'
    if action == 'remove' and not found:
        return settings, 'unchanged'

    found_ids = {id(e) for e in found}
    kept = []
    for entry in entries:
        if id(entry) not in found_ids:
            kept.append(entry)
            continue
        rest = [h for h in entry['hooks'] if not ours(h)]
        if rest:
            changed = dict(entry)
            changed['hooks'] = rest
            kept.append(changed)
    if action == 'add':
        hook = {'type': 'command', 'command': command, 'timeout': 10}
        kept.append({'matcher': spec['matcher'], 'hooks': [hook]})

    result = dict(settings)
    next_hooks = dict(hooks) if hooks is not _MISSING else {}
    if kept:
        next_hooks[event] = kept
    else:
        next_hooks.pop(event, None)
    if next_hooks:
        result['hooks'] = next_hooks
    else:
        result.pop('hooks', None)

    if action == 'remove':
        return result, 'removed'
    return result, 'updated' if found else 'added'


def _reject_constant(name):
    raise ValueError('not JSON: ' + name)


def _make_dirs(path, mode):
    # os.makedirs gives the folders above the last one the default mode.
    if os.path.isdir(path):
        return
    parent = os.path.dirname(path)
    if parent and parent != path:
        _make_dirs(parent, mode)
    try:
        os.mkdir(path, mode)
    except FileExistsError:
        if not os.path.isdir(path):
            raise


def _remove_file(path):
    try:
        os.unlink(path)
    except FileNotFoundError:
        pass


def run(action, settings_path, guard_path, backup_dir):
    hook_command(guard_path)
    exists = os.path.exists(settings_path)
    # A new file in place of the link would lose the link.
    if not exists and os.path.islink(settings_path):
        raise ValueError('%s is a link to a file that does not exist' % settings_path)
    if not exists and action == 'remove':
        return
    # Write through a link, so that a settings.json in another folder stays a link.
    target = os.path.realpath(settings_path) if exists else settings_path
    data = b''
    if exists:
        with open(target, 'rb') as f:
            data = f.read()
    try:
        # A byte that is not UTF-8 stops the change: a replacement character would damage it.
        text = data.decode('utf-8')
        blank = text.strip(JS_SPACE) == ''
        parsed = {} if blank else json.loads(text, parse_constant=_reject_constant)
    except ValueError:
        raise ValueError('%s is not valid JSON' % settings_path)
    settings, state = apply(parsed, action, guard_path)
    if state == 'unchanged':
        return

    found = INDENT.search(text)
    # JSON.stringify uses at most 10 characters of the indent.
    indent = (found.group(1) if found else '  ')[:10]
    newline = '\n' if blank or text.endswith('\n') else ''
    try:
        # A number such as 1e400 reads as infinity. JSON has no form for it, so stop.
        body = json.dumps(settings, indent=indent, ensure_ascii=False, allow_nan=False)
    except ValueError:
        raise ValueError('%s holds a number that is out of range' % settings_path)
    body = LONE_SURROGATE.sub(lambda m: '\\u%04x' % ord(m.group(0)), body)

    if exists and not os.access(target, os.W_OK):
        raise ValueError('%s is read-only' % settings_path)
    if exists and backup_dir:
        _make_dirs(backup_dir, 0o700)
        backup = os.path.normpath(os.path.join(backup_dir, 'settings.json'))
        if not os.path.exists(backup):
            shutil.copy(target, backup)
            print('backed up  settings.json -> %s' % backup)
    temp = os.path.join(os.path.dirname(target), '.settings.json.dotfiles-claude.%d' % os.getpid())
    _remove_file(temp)
    try:
        # The file can hold secrets: no other user can read the copy.
        fd = os.open(temp, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_TRUNC, 0o600)
        with os.fdopen(fd, 'wb') as f:
            f.write((body + newline).encode('utf-8'))
        if exists:
            os.chmod(temp, os.stat(target).st_mode & 0o777)
        now = b''
        if os.path.exists(target):
            with open(target, 'rb') as f:
                now = f.read()
        if now != data:
            raise ValueError('%s changed at the same time. Try again' % settings_path)
        os.rename(temp, target)
    except BaseException:
        _remove_file(temp)
        raise

    what = spec_of(guard_path)['what']
    if state == 'removed':
        print('removed    %s from settings.json' % what)
    else:
        print('%s %s %s settings.json' % (state.ljust(10), what, 'to' if state == 'added' else 'in'))


def main(argv):
    args = (argv + [''] * 4)[:4]
    action, settings_path, guard_path, backup_dir = args
    if action not in ('add', 'remove') or not settings_path or not guard_path:
        print(USAGE, file=sys.stderr)
        return 2
    try:
        run(action, settings_path, guard_path, backup_dir)
    except Exception as error:
        print('hook       not changed (%s)' % error, file=sys.stderr)
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
