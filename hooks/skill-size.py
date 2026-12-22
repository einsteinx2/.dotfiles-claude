#!/usr/bin/env python3
# Checks that a SKILL.md is short enough to survive a compaction. Claude Code keeps only the first
# 5,000 tokens of a skill when it compacts a conversation, about 18,000 characters.
#
# As a PostToolUse hook for Edit and Write (no argument), it reads the tool call on standard
# input. If the call left a SKILL.md over its limit, the hook tells Claude. The edit stays.
#
# As a program: skill-size.py <file or directory>... prints each SKILL.md over its limit and exits
# with status 1 if there is one, or 2 if it cannot read one. It enters a directory that is a
# symlink, and it ignores a file of another name.
#
# A line in the frontmatter sets another limit. Without the reason, it does not count:
#   # size-limit: 25000 The user wants the whole checklist in one file.
#
# install.sh adds the hook to settings.json.

import json
import os
import re
import sys

LIMIT = 18000
FRONTMATTER = re.compile(r'\A---[ \t]*\r?\n(.*?)^---[ \t]*\r?$', re.MULTILINE | re.DOTALL)
OVERRIDE = re.compile(r'^#[ \t]*size-limit:[ \t]*([0-9]+)[ \t]+\S', re.MULTILINE)


def limit_of(text):
    front = FRONTMATTER.match(text)
    found = front and OVERRIDE.search(front.group(1))
    return int(found.group(1)) if found else LIMIT


def problem(path):
    """Returns the text of the problem, or None. Raises OSError or ValueError for a file it cannot read."""
    # newline='' keeps each carriage return, so that the count is the count of `wc -m`.
    with open(path, encoding='utf-8', newline='') as f:
        text = f.read()
    limit = limit_of(text)
    if len(text) <= limit:
        return None
    return '%s has %s characters, and its limit is %s.' % (path, format(len(text), ','), format(limit, ','))


def skipped(folder, name):
    if name == 'worktrees':
        return os.path.basename(os.path.abspath(folder)) == '.claude'
    return name in ('.git', 'node_modules')


def skill_files(root, on_error):
    if not os.path.isdir(root):
        if os.path.basename(root) == 'SKILL.md':
            yield root
        return
    seen = set()
    for folder, dirs, files in os.walk(root, onerror=on_error, followlinks=True):
        real = os.path.realpath(folder)
        if real in seen:
            dirs[:] = []
            continue
        seen.add(real)
        dirs[:] = sorted(d for d in dirs if not skipped(folder, d))
        if 'SKILL.md' in files:
            yield os.path.join(folder, 'SKILL.md')


def hook():
    try:
        path = json.load(sys.stdin)['tool_input']['file_path']
    except (ValueError, KeyError, TypeError):
        return 0
    if not isinstance(path, str) or os.path.basename(path) != 'SKILL.md':
        return 0
    try:
        text = problem(path)
    except (OSError, ValueError):
        return 0
    if text:
        reason = (
            text + ' After a compaction, Claude Code keeps only the first 5,000 tokens of a skill, so the'
            ' later steps get lost. Make it shorter, or move detail to a side file that the skill reads'
            ' when a step needs it (see the rule skill-size.md). If it was over the limit before your'
            ' change and your task is another one, only tell the user, and name /cleanup-skills. Set a'
            ' higher limit only if the user asks for it.'
        )
        print(json.dumps({'decision': 'block', 'reason': reason}))
    return 0


def main(paths):
    if not paths:
        return hook()
    missing = [p for p in paths if not os.path.exists(p)]
    if missing:
        print('skill-size: no such path: ' + ', '.join(missing), file=sys.stderr)
        return 2
    unread = []
    status = 0
    for root in paths:
        for path in skill_files(root, unread.append):
            try:
                text = problem(path)
            except (OSError, ValueError) as error:
                unread.append('%s: %s' % (path, error))
                continue
            if text:
                print(text)
                status = 1
    for error in unread:
        print('skill-size: cannot read %s' % error, file=sys.stderr)
    return 2 if unread else status


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
