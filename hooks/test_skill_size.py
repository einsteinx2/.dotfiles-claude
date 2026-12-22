import json
import os
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
HOOK = os.path.join(HERE, 'skill-size.py')
LIMIT = 18000


def run(*args, **kwargs):
    return subprocess.run([sys.executable, HOOK] + list(args), stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE, universal_newlines=True, **kwargs)


def edit_of(path):
    return run(input=json.dumps({'tool_name': 'Edit', 'tool_input': {'file_path': path}}))


class SkillSizeTest(unittest.TestCase):
    def setUp(self):
        self._dir = tempfile.TemporaryDirectory(prefix='skill-size-')
        self.dir = os.path.realpath(self._dir.name)

    def tearDown(self):
        self._dir.cleanup()

    def skill(self, name, size, front='name: x\n', file='SKILL.md'):
        folder = os.path.join(self.dir, name)
        os.makedirs(folder, exist_ok=True)
        path = os.path.join(folder, file)
        head = '---\n%s---\n' % front
        with open(path, 'w', encoding='utf-8') as f:
            f.write(head + '\u00e9' * (size - len(head)))
        return path

    def raw(self, name, text):
        path = self.skill(name, 0)
        with open(path, 'wb') as f:
            f.write(text if isinstance(text, bytes) else text.encode('utf-8'))
        return path

    def test_the_hook_says_nothing_at_the_limit(self):
        r = edit_of(self.skill('a', LIMIT))
        self.assertEqual((r.returncode, r.stdout), (0, ''))

    def test_the_hook_tells_claude_above_the_limit(self):
        path = self.skill('a', LIMIT + 1)
        r = edit_of(path)
        answer = json.loads(r.stdout)
        self.assertEqual((r.returncode, answer['decision']), (0, 'block'))
        self.assertIn(path + ' has 18,001 characters, and its limit is 18,000.', answer['reason'])

    def test_the_hook_ignores_another_file_and_a_missing_file(self):
        for path in (self.skill('a', LIMIT * 2, file='notes.md'), os.path.join(self.dir, 'SKILL.md')):
            r = edit_of(path)
            self.assertEqual((r.returncode, r.stdout), (0, ''))

    def test_the_hook_ignores_input_that_it_cannot_read(self):
        for text in ('', 'x', '[]', '{}', '{"tool_input": null}', '{"tool_input": {"file_path": 3}}'):
            r = run(input=text)
            self.assertEqual((r.returncode, r.stdout, r.stderr), (0, '', ''), text)

    def test_the_frontmatter_sets_another_limit(self):
        front = 'name: x\n# size-limit: 20000 The user wants one file.\n'
        self.assertEqual(edit_of(self.skill('a', 20000, front)).stdout, '')
        self.assertIn('its limit is 20,000', edit_of(self.skill('b', 20001, front)).stdout)

    def test_the_frontmatter_can_have_crlf_line_ends(self):
        front = '---\r\nname: x\r\n# size-limit: 20000 One file.\r\n---\r\n'
        self.assertEqual(edit_of(self.raw('a', front + 'x' * (20000 - len(front)))).stdout, '')
        self.assertIn('its limit is 20,000', edit_of(self.raw('b', front + 'x' * 20000)).stdout)

    def test_a_carriage_return_counts_as_wc_counts_it(self):
        self.assertIn('has 18,600 characters', edit_of(self.raw('a', 'x\r\n' * 6200)).stdout)

    def test_a_malformed_limit_does_not_count(self):
        for line in ('25000oops', '25,000 One file.', '25000', '25000 ', '-1 One file.', 'x One file.'):
            path = self.skill('a', LIMIT + 1, 'name: x\n# size-limit: %s\nmodel: y\n' % line)
            self.assertIn('its limit is 18,000', edit_of(path).stdout, line)

    def test_a_limit_in_frontmatter_that_does_not_end_does_not_count(self):
        path = self.raw('a', '---\n# size-limit: 90000 One file.\n--- x\n' + 'x' * LIMIT)
        self.assertIn('its limit is 18,000', edit_of(path).stdout)

    def test_a_limit_in_the_body_does_not_count(self):
        path = self.skill('a', LIMIT)
        with open(path, 'a') as f:
            f.write('\n# size-limit: 90000 One file.\n---\n')
        self.assertIn('its limit is 18,000', edit_of(path).stdout)

    def test_the_program_lists_each_long_skill_also_behind_a_link(self):
        self.skill('real/long', LIMIT + 1)
        self.skill('skills/short', 100)
        self.skill('skills/node_modules/x', LIMIT + 1)
        os.symlink(os.path.join(self.dir, 'real/long'), os.path.join(self.dir, 'skills/linked'))
        r = run(os.path.join(self.dir, 'skills'))
        self.assertEqual(r.returncode, 1)
        self.assertEqual(r.stdout.count('\n'), 1)
        self.assertIn('skills/linked/SKILL.md has 18,001', r.stdout)

    def test_the_program_skips_only_the_worktrees_of_claude_code(self):
        self.skill('.claude/worktrees/w/.claude/skills/a', LIMIT + 1)
        self.skill('.claude/skills/worktrees', LIMIT + 1)
        r = run(self.dir)
        self.assertEqual((r.returncode, r.stdout.count('\n')), (1, 1))
        self.assertIn('.claude/skills/worktrees/SKILL.md has', r.stdout)

    def test_the_program_ignores_a_side_file(self):
        r = run(self.skill('a', 100), self.skill('a', LIMIT + 1, file='appendix.md'))
        self.assertEqual((r.returncode, r.stdout), (0, ''))

    def test_the_program_reports_a_file_that_it_cannot_read(self):
        bad = self.raw('bad', b'\xff' * (LIMIT + 1))
        long = self.skill('long', LIMIT + 1)
        r = run(self.dir)
        self.assertEqual(r.returncode, 2)
        self.assertIn('cannot read ' + bad, r.stderr)
        self.assertIn(long + ' has 18,001', r.stdout)
        self.assertEqual((edit_of(bad).returncode, edit_of(bad).stdout), (0, ''))

    def test_the_program_reports_a_folder_that_it_cannot_enter(self):
        if os.geteuid() == 0:
            self.skipTest('root can enter each folder')
        folder = os.path.dirname(self.skill('closed', LIMIT + 1))
        os.chmod(folder, 0)
        try:
            r = run(self.dir)
        finally:
            os.chmod(folder, 0o700)
        self.assertEqual(r.returncode, 2)
        self.assertIn(folder, r.stderr)

    def test_the_program_names_a_path_that_does_not_exist(self):
        r = run(os.path.join(self.dir, 'absent'))
        self.assertEqual(r.returncode, 2)
        self.assertIn('no such path', r.stderr)

    def test_each_skill_of_this_repo_is_within_its_limit(self):
        r = run(os.path.join(HERE, '..', 'skills'), os.path.join(HERE, '..', 'codex', 'skills'))
        self.assertEqual((r.returncode, r.stdout), (0, ''))


if __name__ == '__main__':
    unittest.main()
