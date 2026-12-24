#!/usr/bin/env python3
# Tells Claude when a Bash command found nothing and hid errors, so that a command that failed looks
# like a search with no result. See the rule empty-results.md. It finds these forms:
#   git branch --list 'x*' 2>/dev/null | head      (the pipe also hides the exit code)
#   ls missing 2>/dev/null || echo "not found"     (also with `|| true`)
#   ls missing 2>/dev/null | wc -l                 (prints 0)
#   make 2>&1 | grep error                         (grep drops the message of a failure)
#
# It is a PostToolUse hook for Bash: it reads the finished call on standard input. It only adds a note
# to the result. It never blocks a command and never asks the user, and with an input that it cannot
# read, it says nothing. A command that fails goes to another event, and Claude sees its exit code.
#
# install.sh adds the hook to settings.json.

import json
import os
import re
import shlex
import sys

LOOKUPS = {
    'cat', 'du', 'egrep', 'fd', 'fgrep', 'find', 'grep', 'head', 'jq', 'ls', 'lsof', 'mdfind', 'pgrep',
    'ps', 'readlink', 'rg', 'stat', 'tail', 'tree',
}
# Other subcommands, for example `git fetch`, print nothing when they work.
SUBCOMMANDS = {
    'git': {
        'blame', 'branch', 'cat-file', 'cherry', 'config', 'describe', 'diff', 'for-each-ref', 'grep',
        'log', 'ls-files', 'ls-remote', 'ls-tree', 'merge-base', 'reflog', 'remote', 'rev-list',
        'rev-parse', 'show', 'show-ref', 'stash', 'status', 'tag', 'worktree',
    },
    'gh': {'api', 'issue', 'pr', 'release', 'repo', 'run', 'search', 'workflow'},
}
# These print their result also with --quiet.
NEVER_QUIET = {'git log', 'git ls-remote', 'git reflog', 'git rev-parse', 'git show'}
OPTIONS_WITH_VALUE = {'-C', '-c', '-R', '--repo', '--git-dir', '--work-tree'}
KEYWORDS = {'!', 'do', 'elif', 'else', 'if', 'sudo', 'then', 'time', 'until', 'while', '{'}
PUNCTUATION = '();<>|&\n'
HEREDOC = re.compile(r'<<-?[ \t]*(["\']?)(\w+)\1([^\n]*)\n.*?^[ \t]*\2[ \t]*$', re.MULTILINE | re.DOTALL)
COMMENT = re.compile(r'^[ \t]*#.*$', re.MULTILINE)
PIPE_AT_LINE_END = re.compile(r'(\|&?)[ \t]*\n\s*')
ASSIGNMENT = re.compile(r'\w+=')
# Not a `$(...)`, a variable, or a number.
NAME = re.compile(r'[A-Za-z_][\w.+-]*')


def pipelines(command):
    """Splits a command into pipelines. Each one is a list of programs, and each program a list of words."""
    text = COMMENT.sub('', HEREDOC.sub(r'\3', command)).replace('\\\n', ' ').replace('\\;', '_')
    text = PIPE_AT_LINE_END.sub(r'\1 ', text).rstrip(' \t\n;')
    lexer = shlex.shlex(text, posix=True, punctuation_chars=PUNCTUATION)
    lexer.whitespace = ' \t\r'
    lexer.commenters = ''
    found = [[[]]]
    for word in lexer:
        if word.strip(PUNCTUATION) or '(' not in word and re.search('[<>]', word):
            found[-1][-1].append(word)
        elif word == '|&':
            found[-1][-1] += ['2', '>&', '1']
            found[-1].append([])
        elif word == '|':
            found[-1].append([])
        else:
            found.append([[]])
    return found


def hides_errors(words):
    return any(
        words[i] == '2' and words[i + 1] in ('>', '>>') and words[i + 2] == '/dev/null'
        for i in range(len(words) - 2)
    )


def redirects_output(words):
    """True if the output goes to a file or to /dev/null: then it is always empty."""
    return any(
        word in ('>', '>>', '>|', '&>', '&>>') and (i == 0 or words[i - 1] != '2')
        for i, word in enumerate(words)
    )


def program(words):
    """Returns the words from the name of the program on, with no folder in the name."""
    words = [w.lstrip('`') for w in words]
    while words and (words[0] in KEYWORDS or ASSIGNMENT.match(words[0])):
        words = words[1:]
    return [os.path.basename(words[0])] + words[1:] if words else []


def counts(words):
    """True for a program that prints 0 when it gets no input."""
    words = program(words)
    return bool(words) and (words[0] == 'wc' or words[0].endswith('grep') and any(
        re.match(r'-[a-zA-Z]*c|--count$', w) for w in words[1:]
    ))


def lookup(words):
    """Returns the name of the lookup that these words run, or None."""
    words = program(words)
    name = words[0] if words else None
    if name in LOOKUPS:
        return name
    rest = iter(words[1:])
    for word in rest:
        if word in OPTIONS_WITH_VALUE:
            next(rest, None)
        elif not word.startswith('-'):
            return '%s %s' % (name, word) if word in SUBCOMMANDS.get(name, ()) else None
    return None


def only_status(words):
    """True for a lookup that prints nothing when it finds something, for example `grep -q`."""
    name = lookup(words) or ''
    quiet = '-q' in words or '--quiet' in words
    return (
        name.endswith('grep') and any(re.match(r'-[a-zA-Z]*q|--quiet$|--silent$', w) for w in words)
        or name == 'rg' and quiet
        or name.startswith('git ') and name not in NEVER_QUIET and (quiet or '--is-ancestor' in words)
        or name == 'git cat-file' and '-e' in words
    )


def keeps_matches(words):
    """True for a grep that prints only the lines that match, so it drops the text of an error."""
    words = program(words)
    return bool(words) and words[0].endswith('grep') and not any(
        re.match(r'-[a-zA-Z]*v|--invert-match$', w) for w in words[1:]
    )


def hidden_program(command):
    """Returns the first program whose errors the command hides and whose result it would print, or None."""
    found = pipelines(command)
    # The command ends with the exit status of its last program, so Claude sees if that one failed.
    last = found[-1][-1]
    for pipeline in found:
        if only_status(pipeline[-1]) or any(redirects_output(words) for words in pipeline):
            continue
        for i, words in enumerate(pipeline):
            seen = words is last and words[:1] != ['!']
            name = lookup(words) if hides_errors(words) and not seen else None
            if name:
                return name
            merged = any(words[j:j + 3] == ['2', '>&', '1'] for j in range(len(words)))
            name = (program(words) or [''])[0]
            if merged and NAME.fullmatch(name) and any(keeps_matches(later) for later in pipeline[i + 1:]):
                return name
    return None


def found_nothing(command, output):
    """True if the output is empty or a count of 0, apart from the text of an echo in the command."""
    lines = {line.strip() for line in output.splitlines()} - {''}
    if not lines:
        return True
    programs = [program(words) for pipeline in pipelines(command) for words in pipeline]
    if any(counts(words) for words in programs):
        lines.discard('0')
    return lines <= {' '.join(words[1:]).strip() for words in programs if words and words[0] == 'echo'}


def note(call):
    response = call['tool_response']
    if response.get('backgroundTaskId') or response.get('interrupted'):
        return None
    command = call['tool_input']['command']
    if not found_nothing(command, response['stdout'] + '\n' + response['stderr']):
        return None
    name = hidden_program(command)
    return name and (
        'This command found nothing, but it hid the errors of `%s`, so `%s` can also have failed. Before you'
        ' conclude anything from the empty result, check that it worked. If the command changes nothing, run'
        ' it again so that its errors and its exit code show. If it can change something, do not repeat it:'
        ' look at the state that it leaves. If nothing depends on the result, go on.' % (name, name)
    )


def main():
    try:
        text = note(json.load(sys.stdin))
    except Exception:
        return
    if text:
        print(json.dumps({'hookSpecificOutput': {'hookEventName': 'PostToolUse', 'additionalContext': text}}))


if __name__ == '__main__':
    main()
