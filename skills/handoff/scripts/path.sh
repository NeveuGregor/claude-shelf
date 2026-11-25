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
# Path of the session's handoff file, for /handoff: the key recorded by the optional
# context-canary hook's start script (launch directory, or job) if it exists, otherwise
# the current directory. Kept out of SKILL.md because a `!` line containing `${…}` is
# refused there by the permission check ("A variable in braces…"), and the skill then
# fails to load.
#
# Output: the path, without a trailing newline. Read-only.

D="${CANARY_HANDOFF_DIR:-$HOME/.local/state/claude-canary}"
printf '%s/handoff-%s.md' "$D" "$(cat "$D/.key-$CLAUDE_CODE_SESSION_ID" 2>/dev/null || pwd | sed 's#[^A-Za-z0-9._-]#_#g')"
