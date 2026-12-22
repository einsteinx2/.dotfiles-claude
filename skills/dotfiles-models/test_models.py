import importlib.util
import json
import os
import shlex
import stat
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

TOOL = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'models.py')
MODEL, EFFORT = 'CLAUDE_CODE_SUBAGENT_MODEL', 'CLAUDE_CODE_SUBAGENT_EFFORT'
ROLES = ('rules', 'agent-roles.local.md')
UNDO = ('backups', 'dotfiles-claude', 'models-undo.json')


class Models(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.home = self.temp.name
        self.config = os.path.join(self.home, '.claude')
        self.bin = os.path.join(self.home, 'bin')
        os.mkdir(self.bin)
        self.plan({'authMethod': 'claude.ai', 'apiProvider': 'firstParty', 'subscriptionType': 'max'})

    def command(self, name, body):
        path = os.path.join(self.bin, name)
        with open(path, 'w') as file:
            file.write('#!/bin/sh\n' + body)
        os.chmod(path, 0o755)

    def plan(self, data):
        self.command('claude', "echo '%s'\n" % json.dumps(dict(data, email='person@example.com')))

    def run_tool(self, *args, code=0, **more):
        env = dict({'HOME': self.home, 'PATH': self.bin}, **more)
        done = subprocess.run(
            [sys.executable, TOOL] + list(args), env=env,
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, universal_newlines=True,
            cwd=self.home,
        )
        self.assertEqual(done.returncode, code, done.stdout)
        return done.stdout

    def path(self, *parts):
        return os.path.join(self.config, *parts)

    def write(self, text, *parts):
        os.makedirs(os.path.dirname(self.path(*parts)), exist_ok=True)
        with open(self.path(*parts), 'w') as file:
            file.write(text)

    def read(self, *parts):
        with open(self.path(*parts)) as file:
            return file.read()

    def mode(self, *parts):
        return stat.S_IMODE(os.stat(self.path(*parts)).st_mode)

    def roles(self):
        return self.read('rules', 'agent-roles.local.md')

    def row(self, name):
        for line in self.roles().splitlines():
            cells = [c.strip() for c in line.strip('|').split('|')]
            if cells[0] == name:
                return cells[1:]
        self.fail('no row ' + name)

    def test_first_setup_writes_the_model_into_each_row(self):
        out = self.run_tool('set', 'model=opus', 'preset=balanced')
        self.assertEqual(
            json.loads(self.read('settings.json')), {'env': {MODEL: 'opus', EFFORT: 'medium'}})
        self.assertEqual(self.row('implementer'), ['opus', 'medium'])
        self.assertEqual(self.row('reviewer'), ['opus', 'high'])
        self.assertEqual(self.row('deep-reviewer'), ['opus', 'high'])
        self.assertIn('Review after each change: Claude', self.roles())
        self.assertIn('Work in the main session by default.', self.roles())
        self.assertIn('model of the session -> opus', out)
        self.assertIn('| reviewer | opus | high |', out)

    def test_a_first_setup_without_a_model_changes_nothing(self):
        out = self.run_tool('set', 'reviewer.effort=high', code=3)
        self.assertIn('missing: model, preset', out)
        self.assertIn('recommended preset: balanced\noffer fable: yes\n', out)
        out = self.run_tool('set', 'preset=thorough', code=3)
        self.assertIn('missing: model', out)
        self.assertFalse(os.path.exists(self.config))

    def test_the_model_of_the_session_only_on_request(self):
        self.run_tool('set', 'model=session', 'preset=light')
        self.assertEqual(self.row('reviewer'), ['', 'medium'])
        self.assertEqual(json.loads(self.read('settings.json')), {'env': {EFFORT: 'medium'}})

    def test_one_row_changes_only_that_row(self):
        self.run_tool('set', 'model=opus', 'preset=thorough')
        self.run_tool('set', 'implementer.model=sonnet')
        self.assertEqual(self.row('implementer'), ['sonnet', 'high'])
        self.assertEqual(self.row('deep-reviewer'), ['opus', 'xhigh'])

    def test_a_specific_value_wins_over_model_and_preset(self):
        self.run_tool('set', 'reviewer.effort=max', 'reviewer.model=fable', 'model=opus', 'preset=light')
        self.assertEqual(self.row('reviewer'), ['fable', 'max'])
        self.assertEqual(self.row('implementer'), ['opus', 'medium'])

    def test_settings_keep_each_other_key_and_the_mode(self):
        text = '{\n    "hooks": {"a": "é"},\n    "env": {\n        "OTHER": "1"\n    },\n    "model": "sonnet"\n}\n'
        self.write(text, 'settings.json')
        os.chmod(self.path('settings.json'), 0o600)
        self.run_tool('set', 'model=opus', 'preset=light')
        data = json.loads(self.read('settings.json'))
        self.assertEqual(list(data), ['hooks', 'env', 'model'])
        self.assertEqual(data['env'], {'OTHER': '1', MODEL: 'opus', EFFORT: 'medium'})
        self.assertEqual(data['model'], 'sonnet')
        self.assertIn('é', self.read('settings.json'))
        self.assertIn('\n    "hooks"', self.read('settings.json'))
        self.assertEqual(self.mode('settings.json'), 0o600)

    def test_bad_settings_stop_before_any_write(self):
        for text in ('{"env": ', '[]', '{"env": []}'):
            self.write(text, 'settings.json')
            self.assertIn('settings.json', self.run_tool('set', 'model=opus', 'preset=light', code=1))
            self.assertEqual(self.read('settings.json'), text)
            self.assertFalse(os.path.exists(self.path('rules')))

    def test_the_role_file_keeps_its_other_text(self):
        self.write(
            'Intro.\n\n## My role table\n\nMy words.\n\n| Role | Model | Effort |\n|--|--|--|\n'
            '| `reviewer` | haiku | low |\n| tester | sonnet | low |\n\n## Mine\n\n```\n## not a heading\n```\n\n'
            '## When to delegate\n\nNever.\n', 'rules', 'agent-roles.local.md')
        out = self.run_tool('set', 'model=opus', 'preset=balanced')
        text = self.roles()
        for part in ('Intro.\n', 'My words.', '## Mine\n\n```\n## not a heading\n```', 'Never.\n'):
            self.assertIn(part, text)
        self.assertEqual(self.row('reviewer'), ['opus', 'high'])
        self.assertEqual(self.row('tester'), ['sonnet', 'low'])
        self.assertEqual(self.row('implementer'), ['opus', 'medium'])
        self.assertNotIn('Reviews by Codex', text)
        self.assertIn('When to delegate: not changed', out)

    def test_a_second_run_changes_nothing(self):
        self.run_tool('set', 'model=opus', 'preset=balanced')
        before = self.roles()
        self.assertIn('No file changed', self.run_tool('set', 'model=opus', 'preset=balanced'))
        self.assertEqual(self.roles(), before)
        self.assertIn('No file changed', self.run_tool('set'))
        self.run_tool('undo')
        self.assertFalse(os.path.exists(self.path('rules', 'agent-roles.local.md')))

    def test_undo_and_undo_again(self):
        self.write('{"env": {"OTHER": "1"}, "x": 1}', 'settings.json')
        self.run_tool('set', 'model=opus', 'preset=balanced')
        self.run_tool('set', 'preset=thorough')
        self.run_tool('undo')
        self.assertEqual(self.row('deep-reviewer'), ['opus', 'high'])
        self.run_tool('undo')
        self.assertEqual(self.row('deep-reviewer'), ['opus', 'xhigh'])

    def test_undo_of_the_first_setup_keeps_a_later_change_of_the_settings(self):
        self.write('{"env": {"OTHER": "1"}}', 'settings.json')
        self.run_tool('set', 'model=opus', 'preset=balanced')
        data = json.loads(self.read('settings.json'))
        data['later'] = True
        self.write(json.dumps(data), 'settings.json')
        self.run_tool('undo')
        self.assertEqual(json.loads(self.read('settings.json')), {'env': {'OTHER': '1'}, 'later': True})
        self.assertFalse(os.path.exists(self.path('rules', 'agent-roles.local.md')))

    def test_undo_with_no_backup(self):
        os.makedirs(self.path('backups', 'dotfiles-claude', '20260101-000000'))
        self.assertIn('no earlier change', self.run_tool('undo', code=1))

    def test_a_backup_holds_no_other_setting(self):
        self.write('{"env": {"TOKEN": "secret"}}', 'settings.json')
        self.run_tool('set', 'model=opus', 'preset=balanced')
        self.assertNotIn('secret', self.read(*UNDO))
        self.assertEqual(self.mode(*UNDO), 0o600)
        self.assertEqual(self.mode(*UNDO[:-1]), 0o700)

    def test_reset(self):
        self.write('{"env": {"OTHER": "1"}}', 'settings.json')
        self.run_tool('set', 'model=opus', 'preset=balanced')
        out = self.run_tool('reset')
        self.assertEqual(json.loads(self.read('settings.json')), {'env': {'OTHER': '1'}})
        self.assertFalse(os.path.exists(self.path('rules', 'agent-roles.local.md')))
        self.assertIn('| reviewer | leave out | leave out |', out)
        self.assertIn('warning: an open session can keep the removed default', out)
        self.assertIn('When to delegate: decide yourself', out)
        self.run_tool('undo')
        self.assertEqual(self.row('reviewer'), ['opus', 'high'])

    def test_a_linked_role_file_is_refused(self):
        self.write('## My role table\n', 'other.md')
        os.makedirs(self.path('rules'))
        os.symlink(self.path('other.md'), self.path('rules', 'agent-roles.local.md'))
        self.assertIn('is a link', self.run_tool('set', 'model=opus', 'preset=light', code=1))
        self.assertEqual(self.read('other.md'), '## My role table\n')
        self.assertFalse(os.path.exists(self.path('settings.json')))

    def test_linked_settings_keep_the_link(self):
        self.write('{}', 'real.json')
        os.symlink(self.path('real.json'), self.path('settings.json'))
        self.run_tool('set', 'model=opus', 'preset=light')
        self.assertTrue(os.path.islink(self.path('settings.json')))
        self.assertIn('opus', self.read('real.json'))

    def test_codex(self):
        self.assertIn('not installed', self.run_tool('set', 'review=codex', code=2))
        self.command('codex', 'exit 0\n')
        out = self.run_tool('set', 'review=codex', 'codex-reviewer.effort=high')
        self.assertIn('Review after each change: Codex', self.roles())
        self.assertEqual(self.row('codex-reviewer'), ['', 'high'])
        source = os.path.join(os.path.dirname(TOOL), '..', '..', 'codex', 'skills', 'cr')
        self.assertIn(
            'mkdir -p ~/.agents/skills && ln -s %s ~/.agents/skills/cr'
            % shlex.quote(os.path.realpath(source)), out)
        self.run_tool('set', 'model=opus', 'preset=balanced')
        self.assertIn('Review after each change: Codex', self.roles())
        self.assertEqual(self.row('codex-reviewer'), ['', 'high'])
        self.run_tool('set', 'review=claude', 'codex-reviewer.effort=-')
        self.assertIn('Review after each change: Claude', self.roles())
        self.assertEqual(self.row('codex-reviewer'), ['', ''])
        self.run_tool('set', 'review=codex')
        os.remove(os.path.join(self.bin, 'codex'))
        out = self.run_tool('set', 'review=claude')
        self.assertIn('Review after each change: Codex -> Claude', out)

    def test_delegate(self):
        self.run_tool('set', 'model=opus', 'preset=light', 'delegate=Ask me first.')
        self.assertTrue(self.roles().endswith('## When to delegate\n\nAsk me first.\n'))
        self.run_tool('set', 'delegate=default')
        self.assertIn('Work in the main session by default.', self.roles())
        self.assertNotIn('Ask me first.', self.roles())
        report = self.run_tool('set', 'delegate=Never.').partition('--- message')[0]
        self.assertIn('When to delegate: Never.', report)

    def test_bad_arguments(self):
        for args in (
            [], ['set', 'opus'], ['set', 'model='], ['set', 'model=a b'], ['set', 'model=-'],
            ['set', 'model=a|b'], ['set', 'preset=fast'], ['set', 'reviewer.effort=huge'],
            ['set', 'codex-reviewer.effort=max'], ['set', 'tester.model=opus'], ['set', 'model=a', 'model=b'],
            ['set', 'delegate=x\n## y'], ['show', 'x'], ['set', 'reviewer.model=session'],
        ):
            self.run_tool(*args, code=2)
        self.assertFalse(os.path.exists(self.config))

    def test_show_recommends_by_plan_and_prints_no_personal_data(self):
        login = {'authMethod': 'claude.ai', 'apiProvider': 'firstParty'}
        for data, preset, offer in (
            (dict(login, subscriptionType='max'), 'balanced', 'yes'),
            (dict(login, subscriptionType='team'), 'balanced', 'yes'),
            (dict(login, subscriptionType='pro'), 'light', 'no'),
            (dict(login, subscriptionType='new-plan'), 'light', 'no'),
            ({'authMethod': 'api_key', 'apiProvider': 'firstParty'}, 'light', 'yes'),
            ({}, 'light', 'no'),
        ):
            self.plan(data)
            out = self.run_tool('show')
            self.assertIn('recommended preset: %s\n' % preset, out)
            self.assertIn('offer fable: %s\n' % offer, out)
            self.assertNotIn('person@example.com', out)
        self.command('claude', 'exit 1\n')
        self.assertIn('recommended preset: light', self.run_tool('show'))
        self.assertFalse(os.path.exists(self.config))

    def test_show_names_the_present_setup(self):
        out = self.run_tool('show')
        self.assertIn('current model: none\ncurrent preset: none', out)
        self.run_tool('set', 'model=opus', 'preset=thorough')
        self.assertIn('current model: opus\ncurrent preset: thorough', self.run_tool('show'))
        self.run_tool('set', 'reviewer.model=sonnet', 'reviewer.effort=low')
        self.assertIn('current model: custom\ncurrent preset: custom', self.run_tool('show'))
        self.run_tool('set', 'model=opus', 'preset=balanced', 'default.model=haiku', 'default.effort=low')
        self.assertIn('current model: custom\ncurrent preset: custom', self.run_tool('show'))

    def test_show_warns_about_an_override(self):
        self.write(json.dumps({'env': {'CLAUDE_CODE_EFFORT_LEVEL': 'low'}}), 'settings.json')
        self.assertIn('warning: CLAUDE_CODE_EFFORT_LEVEL is set', self.run_tool('show'))

    def test_a_later_change_keeps_the_empty_cells(self):
        self.run_tool('set', 'model=session', 'preset=light')
        self.run_tool('set', 'reviewer.effort=high')
        self.assertEqual(self.row('reviewer'), ['', 'high'])
        self.run_tool('set', 'implementer.effort=-', 'default.effort=-')
        self.assertEqual(self.row('implementer'), ['', ''])

    def test_a_small_change_adds_no_other_section(self):
        self.assertIn('No file changed', self.run_tool('set', 'review=claude'))
        self.assertFalse(os.path.exists(self.config))
        self.write(json.dumps({'env': {MODEL: 'opus', EFFORT: 'high'}}), 'settings.json')
        self.run_tool('set', 'implementer.model=sonnet')
        self.assertEqual(self.row('implementer'), ['sonnet', ''])
        self.assertNotIn('When to delegate', self.roles())
        self.assertNotIn('Reviews by Codex', self.roles())

    def test_undo_keeps_a_later_edit(self):
        self.run_tool('set', 'model=opus', 'preset=balanced')
        self.run_tool('set', 'reviewer.effort=max')
        self.write(json.dumps({'env': {MODEL: 'haiku', EFFORT: 'low'}}), 'settings.json')
        self.run_tool('undo')
        self.assertEqual(self.row('reviewer'), ['opus', 'high'])
        self.assertIn('haiku', self.read('settings.json'))
        edited = self.roles() + '\n## Mine\n\nMy policy.\n'
        self.write(edited, *ROLES)
        self.assertIn('later edit', self.run_tool('undo', code=1))
        self.assertEqual(self.roles(), edited)

    def test_undo_restores_the_mode_and_an_empty_variable(self):
        settings = {'env': {MODEL: 'opus', EFFORT: ''}}
        self.write(json.dumps(settings), 'settings.json')
        self.run_tool('set', 'delegate=Never.')
        self.assertEqual(json.loads(self.read('settings.json')), settings)
        os.chmod(self.path(*ROLES), 0o600)
        self.run_tool('reset')
        self.run_tool('undo')
        self.assertEqual(json.loads(self.read('settings.json')), settings)
        self.assertEqual(self.mode(*ROLES), 0o600)

    @unittest.skipIf(os.geteuid() == 0, 'root can write a read-only file')
    def test_a_failed_write_changes_nothing(self):
        self.run_tool('set', 'model=opus', 'preset=balanced')
        self.run_tool('set', 'preset=thorough')
        before = self.read('settings.json'), self.roles()
        for folder in ('rules', os.path.join('backups', 'dotfiles-claude')):
            os.chmod(self.path(folder), 0o500)
            try:
                out = self.run_tool('set', 'model=sonnet', 'preset=light', code=1)
            finally:
                os.chmod(self.path(folder), 0o700)
            self.assertIn('Nothing changed.', out)
            self.assertEqual((self.read('settings.json'), self.roles()), before)
        self.run_tool('undo')
        self.assertEqual(self.row('deep-reviewer'), ['opus', 'high'])

    def test_a_change_at_the_same_time_is_kept(self):
        spec = importlib.util.spec_from_file_location('models', TOOL)
        models = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(models)
        with mock.patch.dict(os.environ, {'CLAUDE_CONFIG_DIR': self.config}):
            state = models.read_state()
            self.write('{"other": 1}', 'settings.json')
            with self.assertRaisesRegex(models.Problem, 'changed at the same time'):
                models.save(state, {'model': 'opus', 'effort': 'high', 'role_file': None})
        self.assertEqual(self.read('settings.json'), '{"other": 1}')
        self.assertEqual(os.listdir(self.config), ['settings.json'])

    def test_a_copy_of_the_settings_is_private_from_the_start(self):
        spec = importlib.util.spec_from_file_location('models', TOOL)
        models = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(models)
        self.write('{}', 'settings.json')
        modes = []
        chmod = os.chmod

        def record(path, mode):
            modes.append(stat.S_IMODE(os.stat(path).st_mode))
            chmod(path, mode)

        with mock.patch.object(models.os, 'chmod', record):
            models.replace_text(self.path('settings.json'), '{}', '{"a": 1}', 0o600)
        self.assertEqual(modes, [0o600])

    def test_examples_and_other_tables_are_not_values(self):
        example = (
            '```\nReview after each change: Codex\n\n| Role | Model | Effort |\n|--|--|--|\n'
            '| reviewer | haiku | low |\n```\n')
        other = '| Day | Who |\n|--|--|\n| reviewer | me |\n'
        self.write(
            '## My role table\n\n' + example + '\n' + other + '\n| Role | Model | Effort | Note |\n'
            '|--|--|--|--|\n| reviewer | sonnet | high | mine |\n\n## Reviews by Codex\n\n' + example
            + '\nReview after each change: Claude\n', *ROLES)
        self.assertNotIn('Codex', self.run_tool('show').partition('When to delegate')[0])
        self.run_tool('set', 'reviewer.model=opus')
        text = self.roles()
        self.assertEqual(text.count(example), 2)
        self.assertIn(other, text)
        self.assertRegex(text, r'\| reviewer +\| opus +\| high +\| mine +\|')
        self.assertIn('\nReview after each change: Claude\n', text)

    def test_a_hand_written_table_keeps_its_text(self):
        inner = '````\n```\n| Role | Model |\n|--|--|\n| reviewer | haiku |\n```\n````\n'
        owners = '| Role | Owner |\n|--|--|\n| reviewer | me |\n'
        text = (
            '## My role table\n\n' + inner + '\n' + owners + '\n| Role | Model | Effort | Note |\n|--|--|--|--|\n'
            '| `reviewer` | opus | high | `/cr` and `a\\|b` |\n')
        self.write(text, *ROLES)
        self.run_tool('set', 'default.model=opus')
        for args in ([], ['reviewer.model=opus'], ['review=claude']):
            self.assertIn('No file changed', self.run_tool('set', *args))
        self.assertEqual(self.roles(), text)
        self.run_tool('undo')
        self.assertEqual(json.loads(self.read('settings.json')), {})
        self.run_tool('set', 'reviewer.model=sonnet')
        self.assertIn(inner + '\n' + owners, self.roles())
        self.assertRegex(self.roles(), r'\| reviewer +\| sonnet +\| high +\| `/cr` and `a\\\|b` \|\n')

    def test_an_empty_variable_is_removed_on_request(self):
        self.write(json.dumps({'env': {MODEL: 'opus', EFFORT: ''}}), 'settings.json')
        self.run_tool('set', 'default.effort=-')
        self.assertEqual(json.loads(self.read('settings.json')), {'env': {MODEL: 'opus'}})

    def test_two_rows_for_one_role_are_refused(self):
        self.write(
            '## My role table\n\n| Role | Model | Effort |\n|--|--|--|\n| reviewer | opus | |\n'
            '| reviewer | haiku | |\n', *ROLES)
        self.assertIn('two rows for reviewer', self.run_tool('show', code=1))

    @unittest.skipIf(os.geteuid() == 0, 'root can write a read-only file')
    def test_unusual_settings_stop_before_any_write(self):
        self.write('{"env": {"%s": 3}}' % EFFORT, 'settings.json')
        self.assertIn('is not a string', self.run_tool('set', 'model=opus', 'preset=light', code=1))
        self.write('{"x": 1e400}', 'settings.json')
        self.assertIn('out of range', self.run_tool('set', 'model=opus', 'preset=light', code=1))
        self.write('{}', 'settings.json')
        os.chmod(self.path('settings.json'), 0o444)
        self.assertIn('read-only', self.run_tool('set', 'model=opus', 'preset=light', code=1))
        os.remove(self.path('settings.json'))
        os.symlink(self.path('gone', 'real.json'), self.path('settings.json'))
        self.assertIn('does not exist', self.run_tool('set', 'model=opus', 'preset=light', code=1))
        self.assertEqual(os.listdir(self.config), ['settings.json'])

    def test_a_lone_surrogate_in_the_settings_stays(self):
        self.write('{"x": "\\ud83d"}', 'settings.json')
        self.run_tool('set', 'model=opus', 'preset=light')
        self.assertIn('"\\ud83d"', self.read('settings.json'))

    def test_the_config_folder(self):
        self.run_tool('set', 'model=opus', 'preset=light', CLAUDE_CONFIG_DIR='~/.other')
        self.assertTrue(os.path.isfile(os.path.join(self.home, '.other', 'settings.json')))
        repo = os.path.dirname(os.path.dirname(os.path.dirname(TOOL)))
        for folder in ('relative', '~', '/', os.path.join(repo, 'x')):
            self.assertIn('error:', self.run_tool('show', code=1, CLAUDE_CONFIG_DIR=folder))


if __name__ == '__main__':
    unittest.main()
