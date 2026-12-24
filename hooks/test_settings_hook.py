import importlib.util
import json
import os
import stat
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

TOOL = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'settings-hook.py')
_spec = importlib.util.spec_from_file_location('settings_hook', TOOL)
settings_hook = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(settings_hook)
apply = settings_hook.apply
hook_command = settings_hook.hook_command

GUARD = '/home/me/.dotfiles-claude/hooks/bash-edit-guard.py'
COMMAND = hook_command(GUARD)
ENTRY = {'matcher': 'Bash', 'hooks': [{'type': 'command', 'command': COMMAND, 'timeout': 10}]}
OTHER = {'matcher': '*', 'hooks': [{'type': 'command', 'command': 'other-hook.sh', 'timeout': 10}]}
NODE_ENTRY = {
    'matcher': 'Bash',
    'hooks': [
        {
            'type': 'command',
            'command': 'node "/home/me/.dotfiles-claude/hooks/bash-edit-guard.mjs"',
            'timeout': 10,
        }
    ],
}


def guard_entry(command):
    return {'matcher': 'Bash', 'hooks': [{'type': 'command', 'command': command}]}


def run(*args):
    return subprocess.run(
        [sys.executable, TOOL] + list(args),
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        universal_newlines=True,
    )


def read(path):
    with open(path, encoding='utf-8') as f:
        return f.read()


def write(path, text, mode=None):
    with open(path, 'w', encoding='utf-8') as f:
        f.write(text)
    if mode is not None:
        os.chmod(path, mode)


class ApplyTest(unittest.TestCase):
    def test_add_puts_the_entry_in_empty_settings(self):
        settings, state = apply({}, 'add', GUARD)
        self.assertEqual(state, 'added')
        self.assertEqual(settings, {'hooks': {'PreToolUse': [ENTRY]}})

    def test_add_keeps_each_other_key_each_other_hook_and_the_order(self):
        before = {'env': {'A': '1'}, 'hooks': {'Stop': [OTHER], 'PreToolUse': [OTHER]}, 'model': 'x'}
        settings, state = apply(before, 'add', GUARD)
        self.assertEqual(state, 'added')
        self.assertEqual(list(settings), ['env', 'hooks', 'model'])
        self.assertEqual(list(settings['hooks']), ['Stop', 'PreToolUse'])
        self.assertEqual(settings['hooks'], {'Stop': [OTHER], 'PreToolUse': [OTHER, ENTRY]})
        self.assertEqual(before['hooks']['PreToolUse'], [OTHER])

    def test_add_changes_nothing_when_the_entry_is_there(self):
        before = {'hooks': {'PreToolUse': [ENTRY, OTHER]}}
        settings, state = apply(before, 'add', GUARD)
        self.assertEqual(state, 'unchanged')
        self.assertIs(settings, before)

    def test_add_replaces_the_entry_of_a_clone_at_another_path(self):
        old = guard_entry(hook_command('/old/hooks/bash-edit-guard.py'))
        settings, state = apply({'hooks': {'PreToolUse': [old, OTHER]}}, 'add', GUARD)
        self.assertEqual(state, 'updated')
        self.assertEqual(settings['hooks']['PreToolUse'], [OTHER, ENTRY])

    def test_add_takes_the_guard_out_of_an_entry_that_it_shares_with_another_hook(self):
        shared = {'matcher': '*', 'hooks': [OTHER['hooks'][0], ENTRY['hooks'][0]]}
        settings, state = apply({'hooks': {'PreToolUse': [shared]}}, 'add', GUARD)
        self.assertEqual(state, 'updated')
        self.assertEqual(settings['hooks']['PreToolUse'], [OTHER, ENTRY])

    def test_add_replaces_the_node_entry_of_this_clone(self):
        before = {'hooks': {'PreToolUse': [NODE_ENTRY, OTHER]}}
        settings, state = apply(before, 'add', GUARD)
        self.assertEqual(state, 'updated')
        self.assertEqual(settings['hooks']['PreToolUse'], [OTHER, ENTRY])

    def test_add_replaces_the_node_entry_of_a_clone_at_another_path(self):
        old = guard_entry('node "/old/hooks/bash-edit-guard.mjs"')
        settings, state = apply({'hooks': {'PreToolUse': [old]}}, 'add', GUARD)
        self.assertEqual(state, 'updated')
        self.assertEqual(settings['hooks']['PreToolUse'], [ENTRY])

    def test_add_replaces_a_node_entry_next_to_the_new_entry(self):
        both = {'matcher': 'Bash', 'hooks': [ENTRY['hooks'][0], NODE_ENTRY['hooks'][0]]}
        settings, state = apply({'hooks': {'PreToolUse': [both]}}, 'add', GUARD)
        self.assertEqual(state, 'updated')
        self.assertEqual(settings['hooks']['PreToolUse'], [ENTRY])

    def test_add_keeps_a_hook_of_another_name(self):
        own = guard_entry('bash "/home/me/.claude/hooks/bash-edit-guard.sh"')
        settings, state = apply({'hooks': {'PreToolUse': [own]}}, 'add', GUARD)
        self.assertEqual(state, 'added')
        self.assertEqual(settings['hooks']['PreToolUse'], [own, ENTRY])

    def test_remove_keeps_a_hook_of_another_name_in_this_clone(self):
        own = guard_entry('bash "/home/me/.dotfiles-claude/hooks/bash-edit-guard.sh"')
        before = {'hooks': {'PreToolUse': [own, ENTRY]}}
        settings, state = apply(before, 'remove', GUARD)
        self.assertEqual(state, 'removed')
        self.assertEqual(settings['hooks']['PreToolUse'], [own])

    def test_a_command_that_only_contains_the_path_of_the_hook_stays(self):
        for own in (GUARD + '.local', 'python3 "%s.local"' % GUARD, 'my-wrapper ' + COMMAND):
            before = {'hooks': {'PreToolUse': [guard_entry(own), ENTRY]}}
            self.assertEqual(apply(before, 'add', GUARD), (before, 'unchanged'), own)
            settings, state = apply(before, 'remove', GUARD)
            self.assertEqual(state, 'removed')
            self.assertEqual(settings['hooks']['PreToolUse'], [guard_entry(own)])

    def test_remove_takes_out_the_entry_and_the_empty_keys(self):
        settings, state = apply({'model': 'x', 'hooks': {'PreToolUse': [ENTRY]}}, 'remove', GUARD)
        self.assertEqual(state, 'removed')
        self.assertEqual(settings, {'model': 'x'})

    def test_remove_keeps_each_other_hook(self):
        before = {'hooks': {'PreToolUse': [OTHER, ENTRY], 'Stop': [OTHER]}}
        settings, _ = apply(before, 'remove', GUARD)
        self.assertEqual(settings['hooks'], {'PreToolUse': [OTHER], 'Stop': [OTHER]})

    def test_remove_keeps_the_entry_of_a_clone_at_another_path(self):
        old = guard_entry(hook_command('/old/hooks/bash-edit-guard.py'))
        before = {'hooks': {'PreToolUse': [old]}}
        self.assertEqual(apply(before, 'remove', GUARD)[1], 'unchanged')

    def test_remove_takes_out_the_node_entry_and_the_new_entry_of_this_clone(self):
        before = {'model': 'x', 'hooks': {'PreToolUse': [NODE_ENTRY, OTHER, ENTRY]}}
        settings, state = apply(before, 'remove', GUARD)
        self.assertEqual(state, 'removed')
        self.assertEqual(settings, {'model': 'x', 'hooks': {'PreToolUse': [OTHER]}})

    def test_remove_keeps_the_node_entry_of_a_clone_at_another_path(self):
        old = guard_entry('node "/old/hooks/bash-edit-guard.mjs"')
        nested = guard_entry('node "/x/home/me/.dotfiles-claude/hooks/bash-edit-guard.mjs"')
        before = {'hooks': {'PreToolUse': [old, nested]}}
        self.assertEqual(apply(before, 'remove', GUARD)[1], 'unchanged')

    def test_a_key_of_an_unexpected_type_is_an_error(self):
        with self.assertRaises(ValueError):
            apply([], 'add', GUARD)
        with self.assertRaises(ValueError):
            apply({'hooks': []}, 'add', GUARD)
        with self.assertRaises(ValueError):
            apply({'hooks': {'PreToolUse': {}}}, 'add', GUARD)

    def test_a_wrong_type_in_the_event_of_another_hook_is_an_error(self):
        for action in ('add', 'remove'):
            with self.assertRaisesRegex(ValueError, 'hooks.PostToolUse" is not a list'):
                apply({'hooks': {'PreToolUse': [ENTRY], 'PostToolUse': {}}}, action, GUARD)

    def test_a_path_that_a_shell_cannot_quote_is_an_error(self):
        with self.assertRaises(ValueError):
            hook_command('/home/$USER/hooks/bash-edit-guard.py')
        with self.assertRaises(ValueError):
            hook_command('/home/a"b/hooks/bash-edit-guard.py')

    def test_the_entry_runs_the_guard_with_python3(self):
        self.assertEqual(COMMAND, 'python3 "%s"' % GUARD)


class SecondHookTest(unittest.TestCase):
    SIZE = '/home/me/.dotfiles-claude/hooks/skill-size.py'
    SIZE_ENTRY = {
        'matcher': 'Edit|Write',
        'hooks': [{'type': 'command', 'command': hook_command(SIZE), 'timeout': 10}],
    }

    def test_each_hook_has_its_own_event_and_keeps_the_other(self):
        settings, _ = apply({'hooks': {'PostToolUse': [OTHER]}}, 'add', GUARD)
        settings, state = apply(settings, 'add', self.SIZE)
        self.assertEqual(state, 'added')
        both = {'PostToolUse': [OTHER, self.SIZE_ENTRY], 'PreToolUse': [ENTRY]}
        self.assertEqual(settings['hooks'], both)
        self.assertEqual(apply(settings, 'add', self.SIZE), (settings, 'unchanged'))
        settings, state = apply(settings, 'remove', self.SIZE)
        self.assertEqual(state, 'removed')
        self.assertEqual(settings['hooks'], {'PostToolUse': [OTHER], 'PreToolUse': [ENTRY]})

    def test_two_hooks_of_one_event_do_not_replace_each_other(self):
        path = '/home/me/.dotfiles-claude/hooks/empty-result.py'
        entry = {
            'matcher': 'Bash',
            'hooks': [{'type': 'command', 'command': 'python3 "%s"' % path, 'timeout': 10}],
        }
        settings, _ = apply({}, 'add', self.SIZE)
        settings, state = apply(settings, 'add', path)
        self.assertEqual((state, settings['hooks']), ('added', {'PostToolUse': [self.SIZE_ENTRY, entry]}))
        settings, _ = apply(settings, 'remove', path)
        self.assertEqual(settings['hooks'], {'PostToolUse': [self.SIZE_ENTRY]})

    def test_a_command_that_install_sh_cannot_write_stays(self):
        for command in (
            'python3 "$CLAUDE_PROJECT_DIR/.claude/hooks/bash-edit-guard.py"',
            'python3 ".claude/hooks/bash-edit-guard.py"',
            'node "/home/me/hooks/bash-edit-guard.py"',
            'python3 "/home/me/hooks/bash-edit-guard.mjs"',
        ):
            mine = guard_entry(command)
            settings, state = apply({'hooks': {'PreToolUse': [mine]}}, 'add', GUARD)
            self.assertEqual((state, settings['hooks']['PreToolUse']), ('added', [mine, ENTRY]))

    def test_a_second_add_with_a_relative_path_changes_nothing(self):
        settings, _ = apply({}, 'add', 'hooks/skill-size.py')
        self.assertEqual(apply(settings, 'add', 'hooks/skill-size.py'), (settings, 'unchanged'))

    def test_a_file_that_is_not_a_hook_of_this_repo_is_an_error(self):
        with self.assertRaises(ValueError):
            apply({}, 'add', '/home/me/.dotfiles-claude/hooks/other.py')


class ToolTest(unittest.TestCase):
    def setUp(self):
        self._dir = tempfile.TemporaryDirectory(prefix='settings-hook-')
        self.dir = self._dir.name

    def tearDown(self):
        self._dir.cleanup()

    def path(self, *parts):
        return os.path.join(self.dir, *parts)

    def test_the_tool_creates_settings_json_when_it_is_absent(self):
        file = self.path('settings.json')
        r = run('add', file, GUARD, self.path('backup'))
        self.assertEqual(r.returncode, 0)
        self.assertRegex(r.stdout, '^added +the hook')
        self.assertEqual(json.loads(read(file)), {'hooks': {'PreToolUse': [ENTRY]}})
        self.assertFalse(os.path.exists(self.path('backup')))

    def test_the_tool_backs_up_the_file_keeps_its_format_and_mode_and_is_idempotent(self):
        file = self.path('settings.json')
        before = '{\n    "model": "x",\n    "env": {\n        "A": "1"\n    }\n}\n'
        write(file, before, 0o600)
        first = run('add', file, GUARD, self.path('backup'))
        self.assertEqual(first.returncode, 0)
        self.assertRegex(first.stdout, 'backed up')
        self.assertEqual(read(self.path('backup', 'settings.json')), before)
        after = read(file)
        self.assertTrue(
            after.startswith('{\n    "model": "x",\n    "env": {\n        "A": "1"\n    },\n    "hooks"')
        )
        self.assertTrue(after.endswith('}\n'))
        self.assertEqual(stat.S_IMODE(os.stat(file).st_mode), 0o600)

        second = run('add', file, GUARD, self.path('backup2'))
        self.assertEqual(second.returncode, 0)
        self.assertEqual(second.stdout, '')
        self.assertEqual(read(file), after)
        self.assertFalse(os.path.exists(self.path('backup2')))

        removed = run('remove', file, GUARD, self.path('backup3'))
        self.assertEqual(removed.returncode, 0)
        self.assertRegex(removed.stdout, 'removed +the hook')
        self.assertEqual(read(file), before)

    def test_the_tool_keeps_text_that_is_not_ascii_and_a_file_with_no_final_newline(self):
        file = self.path('settings.json')
        write(file, '{\n\t"name": "café → \U0001f600"\n}')
        self.assertEqual(run('add', file, GUARD).returncode, 0)
        after = read(file)
        self.assertTrue(after.startswith('{\n\t"name": "café → \U0001f600",\n\t"hooks"'))
        self.assertFalse(after.endswith('\n'))

    def test_the_tool_replaces_the_node_entry_and_reports_updated(self):
        file = self.path('settings.json')
        before = {'model': 'x', 'hooks': {'PreToolUse': [OTHER, NODE_ENTRY]}}
        write(file, json.dumps(before, indent=2) + '\n')
        r = run('add', file, GUARD, self.path('backup'))
        self.assertEqual(r.returncode, 0)
        self.assertRegex(r.stdout, '(?m)^updated +the hook for file edits in Bash in settings.json$')
        after = json.loads(read(file))
        self.assertEqual(after, {'model': 'x', 'hooks': {'PreToolUse': [OTHER, ENTRY]}})

    def test_the_tool_changes_nothing_in_a_file_that_is_not_valid_json(self):
        file = self.path('settings.json')
        write(file, '{ // a comment\n}\n')
        r = run('add', file, GUARD, self.path('backup'))
        self.assertEqual(r.returncode, 1)
        self.assertRegex(r.stderr, 'not valid JSON')
        self.assertEqual(read(file), '{ // a comment\n}\n')

    def test_the_tool_changes_nothing_in_a_file_that_is_not_utf8(self):
        file = self.path('settings.json')
        before = b'{"name": "caf\xe9"}\n'
        with open(file, 'wb') as f:
            f.write(before)
        r = run('add', file, GUARD, self.path('backup'))
        self.assertEqual(r.returncode, 1)
        self.assertRegex(r.stderr, 'not valid JSON')
        with open(file, 'rb') as f:
            self.assertEqual(f.read(), before)
        self.assertFalse(os.path.exists(self.path('backup')))

    def test_the_tool_changes_nothing_in_a_file_with_a_number_out_of_range(self):
        file = self.path('settings.json')
        write(file, '{"big": 1e400}\n')
        r = run('add', file, GUARD, self.path('backup'))
        self.assertEqual(r.returncode, 1)
        self.assertRegex(r.stderr, 'out of range')
        self.assertEqual(read(file), '{"big": 1e400}\n')
        self.assertFalse(os.path.exists(self.path('backup')))

    def test_the_tool_writes_through_a_link(self):
        os.mkdir(self.path('real'))
        real = self.path('real', 'settings.json')
        link = self.path('settings.json')
        write(real, '{}\n')
        os.symlink(real, link)
        self.assertEqual(run('add', link, GUARD, self.path('backup')).returncode, 0)
        self.assertEqual(os.readlink(link), real)
        self.assertEqual(json.loads(read(real)), {'hooks': {'PreToolUse': [ENTRY]}})

    def test_the_tool_gives_a_new_file_a_mode_that_only_the_owner_can_read(self):
        file = self.path('settings.json')
        self.assertEqual(run('add', file, GUARD).returncode, 0)
        self.assertEqual(os.stat(file).st_mode & 0o077, 0)

    def test_the_tool_reads_an_empty_file_as_empty_settings(self):
        file = self.path('settings.json')
        write(file, '')
        self.assertEqual(run('add', file, GUARD, self.path('backup')).returncode, 0)
        self.assertEqual(json.loads(read(file)), {'hooks': {'PreToolUse': [ENTRY]}})

    def test_the_tool_changes_nothing_in_a_read_only_file(self):
        if os.geteuid() == 0:
            self.skipTest('root can write a read-only file')
        file = self.path('settings.json')
        write(file, '{}\n', 0o444)
        r = run('add', file, GUARD, self.path('backup'))
        self.assertEqual(r.returncode, 1)
        self.assertRegex(r.stderr, 'read-only')
        self.assertEqual(read(file), '{}\n')
        self.assertEqual(stat.S_IMODE(os.stat(file).st_mode), 0o444)
        self.assertFalse(os.path.exists(self.path('backup')))

    def test_the_tool_keeps_a_link_to_a_file_that_does_not_exist(self):
        link = self.path('settings.json')
        os.symlink(self.path('missing.json'), link)
        r = run('add', link, GUARD, self.path('backup'))
        self.assertEqual(r.returncode, 1)
        self.assertRegex(r.stderr, 'does not exist')
        self.assertEqual(os.readlink(link), self.path('missing.json'))

    def test_the_tool_keeps_a_change_of_another_program(self):
        file = self.path('settings.json')
        write(file, '{}\n')

        def slow_apply(*args):
            write(file, '{"other": 1}\n')
            return apply(*args)

        with mock.patch.object(settings_hook, 'apply', slow_apply):
            with self.assertRaisesRegex(ValueError, 'changed at the same time'):
                settings_hook.run('add', file, GUARD, '')
        self.assertEqual(read(file), '{"other": 1}\n')
        self.assertEqual(os.listdir(os.path.dirname(file)), ['settings.json'])

    def test_remove_does_nothing_when_settings_json_is_absent(self):
        r = run('remove', self.path('settings.json'), GUARD)
        self.assertEqual(r.returncode, 0)
        self.assertFalse(os.path.exists(self.path('settings.json')))

    def test_the_tool_prints_the_usage_for_a_wrong_action(self):
        r = run('change', self.path('settings.json'), GUARD)
        self.assertEqual(r.returncode, 2)
        self.assertRegex(r.stderr, '^usage: settings-hook.py')

    def test_the_backup_folder_is_private(self):
        file = self.path('settings.json')
        write(file, '{}\n')
        backup = self.path('backups', 'dotfiles-claude', 'run')
        self.assertEqual(run('add', file, GUARD, backup).returncode, 0)
        for folder in (self.path('backups'), self.path('backups', 'dotfiles-claude'), backup):
            self.assertEqual(stat.S_IMODE(os.stat(folder).st_mode) & 0o077, 0)


if __name__ == '__main__':
    unittest.main()
