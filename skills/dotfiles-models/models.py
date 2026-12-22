#!/usr/bin/env python3
"""Show and change the model and the effort of the Claude Code subagents.

Usage: models.py show
       models.py set <name>=<value>...
       models.py undo
       models.py reset

The values are in two personal files of the config folder ($CLAUDE_CONFIG_DIR or ~/.claude):
two variables in the `env` block of settings.json, and rules/agent-roles.local.md.

Names of `set`, applied in this order:
  model=<alias>          the default and each role; `session` means the model of the session
  preset=<name>          the efforts: light, balanced, or thorough
  review=<claude|codex>  who reviews after each change
  delegate=<text>        the section "When to delegate"; `default` is the text of the template
  <row>.model=<alias>    one row: default, implementer, reviewer, deep-reviewer,
  <row>.effort=<level>   codex-reviewer, codex-deep-reviewer; `-` empties the cell

Exit 1: a file cannot be read or written. Exit 2: bad arguments. Exit 3: a first setup lacks the
model or the effort. Nothing changed after each of them, unless the error names a file.
"""

import json
import os
import re
import shlex
import shutil
import subprocess
import sys
import tempfile

MODEL_VAR = 'CLAUDE_CODE_SUBAGENT_MODEL'
EFFORT_VAR = 'CLAUDE_CODE_SUBAGENT_EFFORT'
OVERRIDES = ('CLAUDE_CODE_SUBAGENT_MODEL_FORCE', 'CLAUDE_CODE_EFFORT_LEVEL')
ROLES = ('implementer', 'reviewer', 'deep-reviewer')
CODEX_ROLES = ('codex-reviewer', 'codex-deep-reviewer')
CLAUDE_ROWS = ('default',) + ROLES
EFFORTS = ('low', 'medium', 'high', 'xhigh', 'max')
CODEX_EFFORTS = ('low', 'medium', 'high', 'xhigh')
PRESETS = {
    'light': ('medium', 'medium', 'medium', 'medium'),
    'balanced': ('medium', 'medium', 'high', 'high'),
    'thorough': ('high', 'high', 'high', 'xhigh'),
}
ROLE_SECTION = 'My role table'
CODEX_SECTION = 'Reviews by Codex'
DELEGATE_SECTION = 'When to delegate'
NO_DELEGATE = 'Claude decides'
TABLE = re.compile(r'^\|.*(?:\n\|.*)*', re.M)
REVIEW_LINE = re.compile(r'^Review after each change:[ \t]*(\w*).*$', re.M | re.I)

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.realpath(__file__))))
TEMPLATE = os.path.join(REPO, 'examples', 'agent-roles.local.md')


class Problem(Exception):
    def __init__(self, text, code=1):
        super().__init__(text)
        self.code = code


def config_dir():
    """Accept and refuse the same values as install.sh."""
    path = os.environ.get('CLAUDE_CONFIG_DIR') or '~/.claude'
    if path == '~' or path.startswith('~/'):
        path = os.path.expanduser(path)
    if not os.path.isabs(path):
        raise Problem('CLAUDE_CONFIG_DIR must be an absolute path: %s' % path)
    path = os.path.normpath(path)
    if path in ('/', os.path.normpath(os.path.expanduser('~'))):
        raise Problem('CLAUDE_CONFIG_DIR must not be / or your home folder')
    if (os.path.realpath(path) + '/').startswith(REPO + '/'):
        raise Problem('%s is in the repo %s. Use a separate folder.' % (path, REPO))
    return path


def settings_path():
    return os.path.join(config_dir(), 'settings.json')


def role_path():
    return os.path.join(config_dir(), 'rules', 'agent-roles.local.md')


def undo_path():
    return os.path.join(config_dir(), 'backups', 'dotfiles-claude', 'models-undo.json')


def read_text(path):
    try:
        with open(path, encoding='utf-8', newline='') as file:
            return file.read()
    except FileNotFoundError:
        if os.path.islink(path):
            raise Problem('%s is a link to a file that does not exist' % path)
        return None
    except (OSError, UnicodeError) as error:
        raise Problem('cannot read %s: %s' % (path, error))


def file_mode(path):
    return os.stat(path).st_mode & 0o777 if os.path.exists(path) else None


def replace_text(path, old, new, mode):
    """Replace the text `old` of a file with `new`. None means "no file"."""

    def check():
        if read_text(path) != old:
            raise Problem('%s changed at the same time. Try again' % path)

    path = os.path.realpath(path)
    if new is None:
        check()
        os.remove(path)
        return
    os.makedirs(os.path.dirname(path), mode=0o700, exist_ok=True)
    # The file can hold secrets: mkstemp makes a file that no other user can read.
    handle, temp = tempfile.mkstemp(dir=os.path.dirname(path), prefix='.dotfiles-claude.')
    try:
        with os.fdopen(handle, 'w', encoding='utf-8', newline='') as file:
            file.write(new)
        present = file_mode(path)
        os.chmod(temp, mode if present is None else present)
        check()
        os.replace(temp, path)
    except BaseException:
        os.remove(temp)
        raise


# settings.json


def reject_constant(name):
    raise ValueError('not JSON: ' + name)


def load_settings(text):
    if text is None or not text.strip():
        return {}
    try:
        data = json.loads(text, parse_constant=reject_constant)
    except ValueError as error:
        raise Problem('settings.json is not valid JSON: %s' % error)
    if not isinstance(data, dict) or not isinstance(data.get('env', {}), dict):
        raise Problem('settings.json does not hold an object with an object `env`')
    for name in (MODEL_VAR, EFFORT_VAR):
        if not isinstance(data.get('env', {}).get(name, ''), str):
            raise Problem('%s in settings.json is not a string' % name)
    return data


def change_settings(text, model, effort):
    """Return the new text, or the old one if both variables already hold the values.

    None removes a variable. An empty string stays: Claude Code treats an empty effort differently.
    """
    data = load_settings(text)
    old = data.get('env', {})
    env = dict(old)
    for name, value in ((MODEL_VAR, model), (EFFORT_VAR, effort)):
        if value is None:
            env.pop(name, None)
        else:
            env[name] = value
    if env == old:
        return text
    if env:
        if 'env' in data:
            data['env'] = env
        else:
            data = dict([('env', env)] + list(data.items()))
    else:
        data.pop('env', None)
    if not data and text is None:
        return None
    found = re.search(r'^([ \t]+)"', text or '', re.M)
    try:
        # A number such as 1e400 reads as infinity, and JSON has no form for it.
        body = json.dumps(
            data, indent=found.group(1) if found else '  ', ensure_ascii=False, allow_nan=False)
    except ValueError:
        raise Problem('settings.json holds a number that is out of range')
    body = re.sub('[\ud800-\udfff]', lambda m: '\\u%04x' % ord(m.group(0)), body)
    return body + '\n'


# The role file


def visible(text):
    """Blank each fenced block, so that no example counts as a value. Each offset stays the same."""
    lines = text.split('\n')
    fence = ''
    for i, line in enumerate(lines):
        mark = re.match(r'\s*(`{3,}|~{3,})(.*)', line)
        if fence or mark:
            lines[i] = ' ' * len(line)
        if not fence:
            fence = mark.group(1) if mark else ''
        elif mark and mark.group(1).startswith(fence) and not mark.group(2).strip():
            fence = ''
    return '\n'.join(lines)


def split_sections(text):
    """Return the text as a list of [title, text]. The title of the text before a heading is None."""
    starts = [found.start() for found in re.finditer(r'^## ', visible(text), re.M)]
    ends = starts[1:] + [len(text)]
    sections = [[None, text[: starts[0]] if starts else text]]
    for start, end in zip(starts, ends):
        sections.append([text[start + 3 : end].partition('\n')[0].strip(), text[start:end]])
    return sections


def section(sections, title):
    for item in sections:
        if item[0] == title:
            return item
    return None


def find_table(text):
    """Return (start, end, header, rows) of the first table with the header "Role | Model", or None."""
    for found in TABLE.finditer(visible(text)):
        rows = []
        for line in found.group(0).split('\n'):
            # `\|` is a character of a cell. The columns of the user keep their backticks.
            cells = [c.strip() for c in re.split(r'(?<!\\)\|', line.strip().strip('|'))]
            cells[:3] = [c.strip('`') for c in cells[:3]]
            if not set(''.join(cells)) <= set('-: ') or not rows:
                rows.append(cells + [''] * (3 - len(cells)))
        header, rows = rows[0], rows[1:]
        if header[0].lower() != 'role' or 'model' not in header[1].lower():
            continue
        names = [row[0] for row in rows]
        for name in ROLES + CODEX_ROLES:
            if names.count(name) > 1:
                raise Problem('the role file has two rows for %s. Remove one.' % name)
        return found.start(), found.end(), header, rows
    return None


def format_table(header, rows):
    count = max(len(row) for row in [header] + rows)
    lines = [list(row) + [''] * (count - len(row)) for row in [header] + rows]
    widths = [max(len(row[i]) for row in lines) for i in range(count)]
    lines = ['| ' + ' | '.join(c.ljust(w) for c, w in zip(row, widths)) + ' |' for row in lines]
    lines.insert(1, '|' + '|'.join('-' * (w + 2) for w in widths) + '|')
    return '\n'.join(lines)


def put_table(text, values, names):
    """Write the values of the named rows into the role table of the text. Keep all other text."""
    found = find_table(text)
    start, end, header, rows = found or (0, 0, ['Role', 'Model', 'Effort'], [])
    known = {row[0]: row for row in rows}
    for name in names:
        if name not in known:
            known[name] = [name, '', '']
            rows.append(known[name])
        known[name][1:3] = [value or '' for value in values[name]]
    table = format_table(header, rows)
    if found:
        return text[:start] + table + text[end:]
    return text.rstrip('\n') + '\n\n' + table + '\n\n'


def read_state():
    """Return the values of both files, and the two texts."""
    settings_text = read_text(settings_path())
    role_text = read_text(role_path())
    env = load_settings(settings_text).get('env', {})
    values = {name: [None, None] for name in CLAUDE_ROWS + CODEX_ROLES}
    values['default'] = [env.get(MODEL_VAR) or None, env.get(EFFORT_VAR) or None]
    sections = split_sections(role_text or '')
    review = 'claude'
    for title, names in ((ROLE_SECTION, ROLES), (CODEX_SECTION, CODEX_ROLES)):
        found = section(sections, title)
        if not found:
            continue
        table = find_table(found[1])
        for row in table[3] if table else ():
            if row[0] in names:
                values[row[0]] = [row[1] or None, row[2] or None]
        if title == CODEX_SECTION:
            line = REVIEW_LINE.search(visible(found[1]))
            if line and line.group(1).lower() == 'codex':
                review = 'codex'
    return {
        'values': values,
        'review': review,
        'env': env,
        'sections': sections,
        'settings_text': settings_text,
        'role_text': role_text,
        # What `undo` restores.
        'saved': {
            'model': env.get(MODEL_VAR), 'effort': env.get(EFFORT_VAR), 'role_file': role_text,
        },
    }


def effective(values, name):
    """The values that a subagent of this row gets: its own, else the default."""
    own, default = values[name], values['default']
    return [own[0] or default[0], own[1] or default[1]]


def new_role_text(state, values, review, delegate, first):
    """Return the new text. Only a first setup takes the whole template."""
    template = read_text(TEMPLATE)
    if template is None:
        raise Problem('the template %s is missing' % TEMPLATE)
    template_sections = split_sections(template)
    old = template_sections if first and state['role_text'] is None else state['sections']
    sections = [list(item) for item in old]

    item = section(sections, ROLE_SECTION)
    if not item and any(any(values[name]) for name in ROLES):
        item = list(section(template_sections, ROLE_SECTION))
        sections.insert(1, item)
    if item:
        item[1] = put_table(item[1], values, ROLES)

    uses_codex = review == 'codex' or any(any(values[name]) for name in CODEX_ROLES)
    if uses_codex and not section(sections, CODEX_SECTION):
        at = sections.index(item) + 1 if item else 1
        sections.insert(at, list(section(template_sections, CODEX_SECTION)))
    item = section(sections, CODEX_SECTION)
    if item:
        line = 'Review after each change: %s' % review.capitalize()
        found = REVIEW_LINE.search(visible(item[1]))
        if found:
            item[1] = item[1][: found.start()] + line + item[1][found.end() :]
        else:
            heading, _, rest = item[1].partition('\n')
            item[1] = '%s\n\n%s\n\n%s' % (heading, line, rest.lstrip('\n'))
        item[1] = put_table(item[1], values, CODEX_ROLES)

    if delegate:
        body = section(template_sections, DELEGATE_SECTION)[1]
        if delegate != 'default':
            body = '## %s\n\n%s\n' % (DELEGATE_SECTION, delegate.strip())
        item = section(sections, DELEGATE_SECTION)
        if item:
            item[1] = body if item is sections[-1] else body.rstrip('\n') + '\n\n'
        else:
            sections.append([DELEGATE_SECTION, body])
    for before in sections[:-1]:
        if before[1].strip():
            before[1] = before[1].rstrip('\n') + '\n\n'
    return ''.join(text for _, text in sections) or state['role_text']


# The output


def cell(value, fallback):
    return value or fallback


def print_values(state, old=None):
    names = {
        'default': 'each other helper',
        'implementer': 'coding (implementer)',
        'reviewer': 'review of each change (reviewer)',
        'deep-reviewer': 'deep review (deep-reviewer)',
        'codex-reviewer': 'Codex review of each change',
        'codex-deep-reviewer': 'Codex deep review',
    }

    def pair(values, name):
        if name in CODEX_ROLES:
            return tuple(cell(v, 'Codex default') for v in values[name])
        model, effort = effective(values, name)
        return cell(model, 'model of the session'), cell(effort, 'not set')

    def arrow(before, after):
        return after if before == after else '%s -> %s' % (before, after)

    codex = shutil.which('codex') or any(
        s['review'] == 'codex' or any(any(s['values'][name]) for name in CODEX_ROLES)
        for s in (state, old or state))
    rows = []
    for name in ROLES + ('default',) + (CODEX_ROLES if codex else ()):
        now = pair(state['values'], name)
        then = pair(old['values'], name) if old else now
        rows.append((names[name], arrow(then[0], now[0]), arrow(then[1], now[1])))
    print(format_table(('Helper', 'Model', 'Effort'), rows))
    if codex:
        then = old['review'] if old else state['review']
        print('\nReview after each change: ' + arrow(then.capitalize(), state['review'].capitalize()))


def preset_of(values):
    efforts = tuple(effective(values, name)[1] for name in CLAUDE_ROWS)
    for name, wanted in PRESETS.items():
        if efforts == wanted:
            return name
    return 'custom' if any(efforts) else 'none'


def model_of(values):
    models = {effective(values, name)[0] for name in CLAUDE_ROWS}
    if models == {None}:
        return 'none'
    return models.pop() if len(models) == 1 else 'custom'


def account():
    """Return (the preset to recommend, whether to offer the costliest model).

    `claude auth status` also prints the email address, so nothing else of its answer leaves here.
    """
    try:
        done = subprocess.run(
            ['claude', 'auth', 'status', '--json'],
            stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=20,
        )
        data = json.loads(done.stdout.decode('utf-8'))
        if data.get('authMethod') and (
            data['authMethod'] != 'claude.ai' or data.get('apiProvider') != 'firstParty'
        ):
            return 'light', True
        plan = data.get('subscriptionType')
    except (OSError, ValueError, AttributeError, subprocess.SubprocessError):
        plan = None
    if plan in ('max', 'team', 'enterprise'):
        return 'balanced', True
    return 'light', False


def delegate_text(state):
    found = section(state['sections'], DELEGATE_SECTION)
    return found[1].partition('\n')[2].strip() if found else NO_DELEGATE


def warnings(state, old=None):
    if old and any(a and not b for a, b in zip(old['values']['default'], state['values']['default'])):
        print('warning: an open session can keep the removed default until it starts again')
    for name in OVERRIDES:
        if state['env'].get(name) or os.environ.get(name):
            print('warning: %s is set, and it overrides these values' % name)
    if state['review'] == 'codex':
        home = os.environ.get('CODEX_HOME') or os.path.expanduser('~/.codex')
        places = (os.path.expanduser('~/.agents/skills/cr'), os.path.join(home, 'skills', 'cr'))
        if not shutil.which('codex'):
            print('warning: reviews use Codex, but the Codex CLI is not installed')
        elif not any(os.path.isfile(os.path.join(p, 'SKILL.md')) for p in places):
            source = os.path.join(REPO, 'codex', 'skills', 'cr')
            print('warning: link the Codex skill first: mkdir -p ~/.agents/skills && '
                  'ln -s %s ~/.agents/skills/cr' % shlex.quote(source))


def print_message(state, delegate):
    values = state['values']
    row = lambda name: '| %s | %s | %s |' % (
        (name,) + tuple(cell(v, 'leave out') for v in effective(values, name)))
    codex_row = lambda name: '| %s | %s | %s |' % (
        (name,) + tuple(cell(v, 'Codex default') for v in values[name]))
    print('''
--- message for the other sessions ---
The user changed the model and effort settings of the subagents with /dotfiles-models. No reply is necessary.

Two files of the user hold the values: the role table in %(role)s, and the default in the env block of %(settings)s (%(model_var)s, %(effort_var)s). This message holds the full new values, so you do not need to read a file. If you doubt a value, check the two files. In settings.json, read only the two variables. If the message and the files differ, use the files.

New values for each Agent call that has a role:

| Role | Model | Effort |
|------|-------|--------|
%(rows)s

"leave out" means: do not pass that parameter.

Review after each change: %(review)s

Codex values for /cr-codex and /cr-deep-codex (not for an Agent call):

| Codex role | Model | Effort |
|------------|-------|--------|
%(codex_rows)s

When to delegate: %(delegate)s

1. From now on, use these values in place of the role table and of the section "Reviews by Codex" in your instructions.
2. A --model or --effort argument of a skill call still wins. So does an instruction of the user in your conversation.
3. Let each subagent that runs now finish with its old values.
4. If this session does not load the two files above, ignore this message.
--- end of the message ---''' % {
        'role': role_path(), 'settings': settings_path(),
        'model_var': MODEL_VAR, 'effort_var': EFFORT_VAR,
        'rows': '\n'.join(row(name) for name in ROLES),
        'codex_rows': '\n'.join(codex_row(name) for name in CODEX_ROLES),
        'review': state['review'].capitalize(), 'delegate': delegate,
    })


# The commands


def save(state, after, role_mode=0o644):
    """Write both files and the record for `undo`, or change nothing. Return the changed files."""
    before = state['saved']
    settings_text = change_settings(state['settings_text'], after['model'], after['effort'])
    files = [
        item for item in (
            (settings_path(), state['settings_text'], settings_text, 0o600),
            (role_path(), state['role_text'], after['role_file'], role_mode),
        ) if item[1] != item[2]
    ]
    if not files:
        return []
    for path, _, _, _ in files:
        if path == role_path() and os.path.islink(path):
            raise Problem('%s is a link. Make it a plain file first. Nothing changed.' % path)
        if os.path.exists(path) and not os.access(path, os.W_OK):
            raise Problem('%s is read-only. Nothing changed.' % path)
    record = json.dumps(
        {'before': before, 'after': after, 'role_mode': file_mode(role_path())}, indent=2) + '\n'

    done = []
    try:
        for path, old, new, mode in files + [(undo_path(), read_text(undo_path()), record, 0o600)]:
            old_mode = file_mode(path)
            replace_text(path, old, new, mode)
            done.append((path, new, old, old_mode))
    except (OSError, UnicodeError, Problem) as error:
        kept = []
        for path, new, old, mode in reversed(done):
            try:
                replace_text(path, new, old, mode)
            except (OSError, Problem):
                kept.append(path)
        end = 'These files keep the new values: ' + ', '.join(kept) if kept else 'Nothing changed.'
        raise Problem('cannot write: %s. %s' % (error, end))
    return [os.path.basename(item[0]) for item in files]


def finish(old, changed):
    if not changed:
        print('No file changed: the values are already set.')
        return
    state = read_state()
    print_values(state, old)
    delegate = delegate_text(state)
    if delegate == delegate_text(old):
        delegate = 'not changed'
    else:
        print('\nWhen to delegate: ' + delegate)
    print('\nchanged: ' + ', '.join(changed))
    warnings(state, old)
    print_message(state, 'decide yourself' if delegate == NO_DELEGATE else delegate)


def print_account():
    preset, offer = account()
    print('recommended preset: %s' % preset)
    print('offer fable: %s' % ('yes' if offer else 'no'))


def show():
    state = read_state()
    print_values(state)
    print('\nWhen to delegate: ' + delegate_text(state))
    warnings(state)
    print('\n--- for the skill, not for the user ---')
    print('current model: %s' % model_of(state['values']))
    print('current preset: %s' % preset_of(state['values']))
    print_account()
    print('codex installed: %s' % ('yes' if shutil.which('codex') else 'no'))


def parse(pairs):
    found = {}
    for pair in pairs:
        name, equals, value = pair.partition('=')
        value = value.strip()
        row, _, field = name.partition('.')
        if not equals or not value or name in found:
            raise Problem('bad or repeated argument: %s' % pair, 2)
        if name == 'preset':
            valid = value in PRESETS
        elif name == 'review':
            value = value.lower()
            valid = value in ('claude', 'codex')
        elif name == 'delegate':
            valid = not re.search(r'^## ', value, re.M)
        elif name == 'model' or (field == 'model' and row in CLAUDE_ROWS + CODEX_ROLES):
            # Only `model` takes `session`, and only one row takes `-`.
            valid = value != ('-' if name == 'model' else 'session') and re.match(
                r'^(-|[A-Za-z0-9][\w.:\[\]-]*)$', value)
        elif field == 'effort' and row in CLAUDE_ROWS + CODEX_ROLES:
            valid = value == '-' or value in (CODEX_EFFORTS if row in CODEX_ROLES else EFFORTS)
        else:
            raise Problem('unknown name: %s' % name, 2)
        if not valid:
            raise Problem('bad value: %s' % pair, 2)
        found[name] = value
    return found


def set_values(pairs):
    wanted = parse(pairs)
    state = read_state()
    values = {name: list(pair) for name, pair in state['values'].items()}
    session = wanted.get('model') == 'session'
    for name, value in wanted.items():
        if name == 'model':
            for row in CLAUDE_ROWS:
                values[row][0] = None if session else value
    if 'preset' in wanted:
        for row, effort in zip(CLAUDE_ROWS, PRESETS[wanted['preset']]):
            values[row][1] = effort
    for name, value in wanted.items():
        row, dot, field = name.partition('.')
        if dot:
            values[row][0 if field == 'model' else 1] = None if value == '-' else value
    review = wanted.get('review', state['review'])
    if wanted.get('review') == 'codex' and not shutil.which('codex'):
        raise Problem('the Codex CLI is not installed. Nothing changed.', 2)

    # Only a first setup must be complete. A later change keeps each cell that the user left empty.
    first = not any(any(state['values'][name]) for name in CLAUDE_ROWS) and any(
        n in ('model', 'preset') or n.partition('.')[0] in CLAUDE_ROWS for n in wanted)
    missing = []
    if first:
        if not session and not all(effective(values, name)[0] for name in ROLES):
            missing.append('model')
        if not all(effective(values, name)[1] for name in ROLES):
            missing.append('preset')
    if missing:
        print_account()
        raise Problem('missing: %s. Nothing changed.' % ', '.join(missing), 3)

    after = dict(state['saved'])
    # The role file can be written by hand. Do not format it again if none of its values change.
    if first or 'delegate' in wanted or review != state['review'] or any(
            values[name] != state['values'][name] for name in ROLES + CODEX_ROLES):
        after['role_file'] = new_role_text(state, values, review, wanted.get('delegate'), first)
    for key, old, new in zip(('model', 'effort'), state['values']['default'], values['default']):
        if new != old or wanted.get('default.' + key) == '-':
            after[key] = new
    finish(state, save(state, after))


def reset():
    state = read_state()
    finish(state, save(state, {'model': None, 'effort': None, 'role_file': None}))


def undo():
    text = read_text(undo_path())
    if text is None:
        raise Problem('there is no earlier change to undo')
    try:
        record = json.loads(text)
        before, after, role_mode = record['before'], record['after'], record['role_mode']
        pairs = [(key, before[key], after[key]) for key in ('model', 'effort', 'role_file')]
    except (ValueError, KeyError, TypeError) as error:
        raise Problem('cannot read %s: %s' % (undo_path(), error))
    state = read_state()
    target = dict(state['saved'])
    for key, old, new in pairs:
        if old == new or target[key] == old:
            continue
        if target[key] != new:
            place = role_path() if key == 'role_file' else settings_path()
            raise Problem(
                '%s has a later edit that undo would lose. Nothing changed. '
                'The old values are in %s' % (place, undo_path()))
        target[key] = old
    finish(state, save(state, target, 0o644 if role_mode is None else role_mode))


def main(argv):
    command, rest = (argv[0] if argv else ''), argv[1:]
    try:
        if command == 'set':
            set_values(rest)
        elif command in ('show', 'undo', 'reset') and not rest:
            {'show': show, 'undo': undo, 'reset': reset}[command]()
        else:
            print(__doc__.strip(), file=sys.stderr)
            return 2
    except Problem as problem:
        print('error: %s' % problem, file=sys.stderr)
        return problem.code
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
