import json
import os
import subprocess
import sys
import unittest

HOOK = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'empty-result.py')


def run(text):
    return subprocess.run([sys.executable, HOOK], input=text, stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE, universal_newlines=True)


def result_of(command, stdout='', **response):
    call = {
        'hook_event_name': 'PostToolUse',
        'tool_name': 'Bash',
        'tool_input': {'command': command},
        'tool_response': dict({'stdout': stdout, 'stderr': '', 'interrupted': False}, **response),
    }
    return run(json.dumps(call))


class EmptyResultTest(unittest.TestCase):
    def assert_note(self, program, command, stdout=''):
        r = result_of(command, stdout)
        self.assertEqual((r.returncode, r.stderr), (0, ''), command)
        self.assertNotEqual(r.stdout, '', command)
        answer = json.loads(r.stdout)
        # Only a note: no other key, so no decision that blocks the command or asks the user.
        self.assertEqual(list(answer), ['hookSpecificOutput'])
        output = answer['hookSpecificOutput']
        self.assertEqual(sorted(output), ['additionalContext', 'hookEventName'])
        self.assertEqual(output['hookEventName'], 'PostToolUse')
        self.assertIn('hid the errors of `%s`' % program, output['additionalContext'])

    def assert_silent(self, command, stdout='', **response):
        r = result_of(command, stdout, **response)
        self.assertEqual((r.returncode, r.stdout, r.stderr), (0, '', ''), command)

    def test_a_lookup_that_hides_its_errors(self):
        for program, command in (
            ('ls', 'ls /missing 2>/dev/null | head'),
            ('ls', 'ls /missing 2> /dev/null || true'),
            ('grep', 'cd /repo && grep -rn "a | b" src 2>/dev/null; true'),
            ('git branch', "git -C /repo --no-pager branch --list 'x*' 2>/dev/null | head"),
            ('gh pr', 'GH_TOKEN=x gh pr list 2>/dev/null | head'),
            ('git branch', 'for b in $(git branch 2>/dev/null); do git log -1 "$b"; done'),
            ('find', 'find . -name x -exec rm {} \\; 2>/dev/null | sort'),
            ('cat', "# don't stop here\n/bin/cat /missing 2>/dev/null | head"),
            ('ls', 'x=1\nif true; then ls \\\n  /missing 2>/dev/null | head; fi'),
        ):
            self.assert_note(program, command)

    def test_a_text_that_only_the_command_itself_prints(self):
        self.assert_note('ls', 'ls /missing 2>/dev/null || echo "not found"', 'not found\n')
        self.assert_note('ls', 'echo "=== files"; ls /missing 2>/dev/null; true', '=== files\n')
        self.assert_note('ls', 'ls /missing 2>/dev/null | wc -l', '       0\n')
        self.assert_note('cat', 'cat /missing 2>/dev/null | grep -c x', '0\n')
        # A value, not a count.
        self.assert_silent('jq .exit_code x.json 2>/dev/null | head', '0\n')
        self.assert_silent('ls 0 2>/dev/null; true', '0\n')
        self.assert_silent('ls /tmp 2>/dev/null || echo "not found"', 'a.txt\n')
        # A lookup that found its own argument.
        self.assert_silent('ls /etc/hosts 2>/dev/null | head', '/etc/hosts\n')
        self.assert_silent('echo "=== x"; ls /etc/hosts 2>/dev/null; true', '=== x\n/etc/hosts\n')

    def test_an_error_that_a_grep_drops(self):
        self.assert_note('make', 'make all 2>&1 | grep error | head')
        self.assert_note('make', 'make all |& grep error')
        self.assert_note('make', 'make all 2>&1 |\n  grep error')
        self.assert_note('make', 'make all 2>&1 | \n  grep error')
        self.assert_note('make', 'make all |&\n  grep error')
        self.assert_silent('make all 2>&1 | grep -v warning')
        self.assert_silent('make all 2>&1 | tail')
        self.assert_silent('make all | grep error')

    def test_an_empty_output_that_is_normal(self):
        for command in (
            'ls /missing | head',
            'mkdir /x 2>/dev/null || true',
            'git fetch 2>/dev/null; true',
            'command -v go >/dev/null 2>&1; true',
            'ls /a 2>/dev/null > list.txt',
            'ls /a 2>/dev/null | sort > list.txt',
            'make > build.log 2>&1 | grep x',
            "cat > run.sh <<'EOF'\nls /missing 2>/dev/null | head\nEOF",
            'echo "ls 2>/dev/null" | sh',
        ):
            self.assert_silent(command)

    def test_a_lookup_whose_exit_code_claude_sees(self):
        # A failure of the last program is a failure of the command, and that goes to another event.
        self.assert_silent('ls /empty 2>/dev/null')
        self.assert_silent('cd /repo && find . -name x 2>/dev/null;\n')
        self.assert_silent('cd /repo && find . -name x -exec ls {} 2>/dev/null \\;')
        self.assert_note('grep', '! grep -r x /missing 2>/dev/null')

    def test_a_lookup_that_answers_with_its_exit_code(self):
        self.assert_silent('grep -rq x src 2>/dev/null && echo found', 'found\n')
        self.assert_silent('git diff --quiet 2>/dev/null; true')
        self.assert_silent('git cat-file -e HEAD:a 2>/dev/null && echo there', 'there\n')
        self.assert_silent('git merge-base --is-ancestor a b 2>/dev/null && echo merged', 'merged\n')
        self.assert_silent('git show-ref -q --verify refs/heads/x 2>/dev/null && echo there', 'there\n')
        self.assert_silent('rg -q x src 2>/dev/null && echo found', 'found\n')
        self.assert_silent('cat a.txt 2>/dev/null | grep -q x')
        self.assert_silent('make all 2>&1 | grep -q error; true')
        # These print their result also with --quiet.
        self.assert_note('git ls-remote', 'git ls-remote --quiet origin x 2>/dev/null | head')
        self.assert_note('git rev-parse', 'git rev-parse --verify --quiet HEAD 2>/dev/null | head')
        # Here the options have another meaning.
        self.assert_note('gh pr', "gh pr list --json title -q '.[]' 2>/dev/null | head")
        self.assert_note('git grep', 'git grep -e x 2>/dev/null | head')
        self.assert_note('find', 'find . -name x -print -quit 2>/dev/null | head')

    def test_a_command_that_can_change_something(self):
        r = result_of('gh api -X POST repos/o/r/dispatches 2>/dev/null; true')
        self.assertIn('If it can change something, do not repeat it', r.stdout)

    def test_a_command_that_still_runs_or_that_the_user_stopped(self):
        command = 'ls /missing 2>/dev/null; true'
        self.assert_note('ls', command)
        self.assert_silent(command, backgroundTaskId='b1')
        self.assert_silent(command, interrupted=True)

    def test_an_input_that_it_cannot_read(self):
        for text in ('', 'no json', '[]', '{}', '{"tool_input": {"command": 1}, "tool_response": "x"}'):
            r = run(text)
            self.assertEqual((r.returncode, r.stdout, r.stderr), (0, '', ''), text)
        self.assert_silent("ls 'no closing quote 2>/dev/null | head")


if __name__ == '__main__':
    unittest.main()
