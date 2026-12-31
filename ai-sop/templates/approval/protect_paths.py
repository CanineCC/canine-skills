#!/usr/bin/env python3
"""A Claude Code PreToolUse hook that makes the repository's approval points real for the agent: an Edit, Write or
NotebookEdit of a path listed in .ai-sop/protected-paths.txt is refused, with the reason, so the agent stops and asks the
person to make or approve the change. Every other call passes silently.

.ai-sop/protected-paths.txt holds one pattern per line, from the repository root ("#" starts a comment):
    controls/*.lock               a glob
    architecture-exceptions.txt   one file
    docs/adr/                     a folder and everything in it

Wire it in .claude/settings.json:
    {"hooks": {"PreToolUse": [{"matcher": "Edit|Write|MultiEdit|NotebookEdit",
       "hooks": [{"type": "command", "command": "python3 \\"$CLAUDE_PROJECT_DIR/.ai-sop/protect_paths.py\\""}]}]}}

It guards the agent's file tools, not a shell command that writes a file: the platform's own protection (code owners
and a protected branch) is what holds for every route. Standard library only. A call it cannot read passes; a list of
approval points it cannot read refuses every edit, with why, because passing then would open every approval point at once.
"""
import fnmatch
import json
import os
import pathlib
import sys


def protected(root: pathlib.Path) -> list[str]:
    f = root / '.ai-sop' / 'protected-paths.txt'
    if not f.is_file():
        return []
    lines = (line.split('#', 1)[0].strip() for line in f.read_text().splitlines())
    return [line for line in lines if line]


def matches(rel: str, pattern: str) -> bool:
    if pattern.endswith('/'):
        return rel.startswith(pattern)
    return fnmatch.fnmatchcase(rel, pattern)


def main() -> int:
    try:
        event = json.load(sys.stdin)
        root = pathlib.Path(os.environ.get('CLAUDE_PROJECT_DIR') or event.get('cwd') or '.').resolve()
        tool_input = event.get('tool_input') or {}
        target = tool_input.get('file_path') or tool_input.get('notebook_path')
        if not target:
            return 0
        path = pathlib.Path(target)
        path = (path if path.is_absolute() else root / path).resolve()
        try:
            rel = path.relative_to(root).as_posix()
        except ValueError:
            return 0
        try:
            patterns = protected(root)
        except (OSError, UnicodeDecodeError) as e:
            return deny(f'.ai-sop/protected-paths.txt exists but cannot be read ({type(e).__name__}: {e}), so no edit can be '
                        'checked against the approval points. Stop and tell the person: the file needs fixing first.')
        hit = next((p for p in patterns if matches(rel, p)), None)
        if hit is None:
            return 0
        return deny(f'{rel} is an approval point ({hit} in .ai-sop/protected-paths.txt): do not change it yourself. '
                    'Stop, tell the person what you want to change and why, and let them make or approve it.')
    except Exception:
        # The event itself could not be read (not JSON, an unexpected shape): there is no path to judge, and a hook that
        # failed the call here would block every edit for a reason that has nothing to do with the approval points.
        return 0


def deny(reason: str) -> int:
    print(json.dumps({'hookSpecificOutput': {
        'hookEventName': 'PreToolUse',
        'permissionDecision': 'deny',
        'permissionDecisionReason': reason,
    }}))
    return 0


if __name__ == '__main__':
    sys.exit(main())
