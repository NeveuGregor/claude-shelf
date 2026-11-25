#!/bin/bash
# This file is part of claude-shelf.
#
# claude-shelf - A library of building blocks for Claude Code.
#
# @author    Neveu Grégor <contact.neveugregor@proton.me>
# @copyright 2026 Neveu Grégor
# @license   CeCILL-B Free Software License Agreement
#
# Governed by the CeCILL-B license under French law — http://www.cecill.info
#
# Repository state of the current directory, for /handoff. Kept out of SKILL.md because
# a `!` line containing shell operators (&&, ||, groups, subshells) is refused there by
# the permission check, and the skill then fails to load.
# CVS: only the sticky tag, read from disk; status, diff and -n update query the server
# and are left to the model on demand. Git: everything is local.
#
# Output: plain-text state on stdout. Read-only.

if [ -d CVS ]; then
  printf -- '- CVS, sticky tag: %s\n' "$(cat CVS/Tag 2>/dev/null || echo 'HEAD (no sticky tag)')"
else
  echo "- CVS: N/A"
fi

if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "- git, branch: $(git branch --show-current)"
  echo "- git, status (first 50 lines):"
  git status --short | head -50
  echo "- git, uncommitted diff (stat):"
  git diff --stat
  echo "- git, staged diff (stat):"
  git diff --cached --stat
  echo "- git, last 5 commits:"
  git log --oneline -5
else
  echo "- git: N/A"
fi
