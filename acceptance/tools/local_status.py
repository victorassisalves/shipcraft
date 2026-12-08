#!/usr/bin/env python3
"""local_status.py <gh> <sha> <total> <seconds> <owner/repo>: post the acceptance/local status.

run.sh calls it after a green full run whose result it saved (item 162). An empty <owner/repo>
(origin is not a GitHub repository) posts nothing. It never fails the run: it always exits 0.
"""
import subprocess
import sys


def main():
    gh, sha, total, seconds, repo = sys.argv[1:6]
    if not repo:
        print('run.sh: warning: acceptance/local status was not published (origin is not a GitHub repository).')
        return 0
    try:
        subprocess.run([gh, 'api', '--hostname', 'github.com', f'repos/{repo}/statuses/{sha}',
                        '-f', 'state=success', '-f', 'context=acceptance/local',
                        '-f', f'description={total}/{total} local, {seconds} s'],
                       timeout=10, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except (OSError, subprocess.SubprocessError):
        print('run.sh: warning: acceptance/local status was not published (gh failed or commit unavailable).')
    return 0


if __name__ == '__main__':
    sys.exit(main())
