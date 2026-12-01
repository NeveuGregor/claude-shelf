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
# PreToolUse (Write): requires a license header on every source file written under
# LICENSE_GUARD_ROOTS whose extension is in LICENSE_GUARD_EXT. The header is checked in
# the first LICENSE_GUARD_LINES lines of the content: it must match the extended regular
# expression LICENSE_GUARD_PATTERN.
# Adapted from the license_lint.sh hook by Quentin (@dev-quentin). Changes: JSON deny (like the other
# bricks), Write only, configurable pattern / extensions / roots.
#
# Write only: the rule applies to file creation and full rewrites (a rewrite that drops
# the header is caught). Edit is deliberately not checked: legacy files without a header
# would raise noise on every fix. To extend the rule to Edit, calibrate first (check that
# all the existing code already carries the header).
#
# Wired in the user-level settings.json, so it also fires when the session is launched
# outside the project, which a project-level hook does not.

set -u
set -f   # the lists below hold paths and extensions: never expand them against the disk
LICENSE_GUARD_ROOTS="${LICENSE_GUARD_ROOTS:-${CLAUDE_PROJECT_DIR:-$PWD}}"
LICENSE_GUARD_EXT="${LICENSE_GUARD_EXT:-php js ts vue py sh}"
LICENSE_GUARD_PATTERN="${LICENSE_GUARD_PATTERN:-SPDX-License-Identifier|@license|[Cc]opyright}"
LICENSE_GUARD_LINES="${LICENSE_GUARD_LINES:-30}"
LICENSE_GUARD_HINT="${LICENSE_GUARD_HINT:-}"

INPUT=$(cat)
TOOL=$(jq -r '.tool_name // empty' <<< "$INPUT")
FILE=$(jq -r '.tool_input.file_path // empty' <<< "$INPUT")

[ -n "$FILE" ] || exit 0
[ "$TOOL" = "Write" ] || exit 0

IN_SCOPE=0
for ROOT in $LICENSE_GUARD_ROOTS; do
  case "$FILE" in "${ROOT%/}"/*) IN_SCOPE=1 ;; esac
done
[ "$IN_SCOPE" = 1 ] || exit 0

MATCH=0
for E in $LICENSE_GUARD_EXT; do
  case "$FILE" in *."$E") MATCH=1 ;; esac
done
[ "$MATCH" = 1 ] || exit 0

CONTENT=$(jq -r '.tool_input.content // empty' <<< "$INPUT")
# An invalid pattern makes grep fail (exit 2): every Write is then denied, loudly,
# with the pattern in the message.
if head -n "$LICENSE_GUARD_LINES" <<< "$CONTENT" | grep -qE -- "$LICENSE_GUARD_PATTERN"; then
  exit 0
fi

REASON="License header missing in $FILE: one of the first $LICENSE_GUARD_LINES lines must match /$LICENSE_GUARD_PATTERN/."
[ -n "$LICENSE_GUARD_HINT" ] && REASON+=" Add at the top of the file:
$LICENSE_GUARD_HINT"

jq -n --arg reason "$REASON" '{
  hookSpecificOutput: {
    hookEventName: "PreToolUse",
    permissionDecision: "deny",
    permissionDecisionReason: $reason
  }
}'
exit 0
