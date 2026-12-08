#!/usr/bin/env python3
"""origin_repo.py <dir>: print <owner>/<repo> of the github.com repository <dir>'s origin names.

Prints nothing and exits 1 when there is no origin, git fails, the host is not github.com,
or the path is not exactly owner/repo (item 162). run.sh posts its acceptance/local status there.
"""
import re
import subprocess
import sys

NAME = r'[A-Za-z0-9._-]+'


def repo_of(url):
    url = url.strip()
    m = re.fullmatch(r'(?:https?|ssh|git)://(?:[^@/]*@)?([^/:]+)(?::\d+)?/(.*)', url)
    if not m:
        m = re.fullmatch(r'(?:[^@/:]+@)?([^/:]+):(?!//)(.*)', url)
    if not m or m.group(1).lower() != 'github.com':
        return None
    path = m.group(2)
    if path.endswith('/'):
        path = path[:-1]
    if path.endswith('.git'):
        path = path[:-4]
    m = re.fullmatch(f'({NAME})/({NAME})', path)
    if not m or {m.group(1), m.group(2)} & {'.', '..'}:
        return None
    return f'{m.group(1)}/{m.group(2)}'


def main():
    if len(sys.argv) != 2:
        return 1
    try:
        r = subprocess.run(['git', '-C', sys.argv[1], 'remote', 'get-url', 'origin'],
                           capture_output=True, text=True, timeout=10)
    except (OSError, ValueError, subprocess.SubprocessError):
        return 1
    repo = repo_of(r.stdout) if r.returncode == 0 else None
    if not repo:
        return 1
    print(repo)
    return 0


if __name__ == '__main__':
    sys.exit(main())
