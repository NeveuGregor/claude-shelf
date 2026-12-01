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
# PostToolUse (Write): direct-access guard on new legacy PHP include/class files. A file
# under DIRECT_ACCESS_ROOTS whose path matches one of the globs of DIRECT_ACCESS_FILES
# (default: *.inc.php *.class.php) must carry the guard in its first DIRECT_ACCESS_LINES
# lines: a line matching the extended regular expression DIRECT_ACCESS_PATTERN.
#
# Scope by file suffix, calibrated on the existing code of the project this was written
# for: 94% of its .inc.php and 96% of its .class.php files carried the guard, whereas
# the front controllers (entry points reached directly), the namespaced modern code, the
# CLI scripts and the vendored code never use it and must not be flagged. Restricting the
# hook to include/class suffixes keeps it silent on all of those. Calibrate your own globs
# the same way before trusting the hook.

set -f   # the lists below hold paths and globs: never expand them against the disk
DIRECT_ACCESS_ROOTS="${DIRECT_ACCESS_ROOTS:-${CLAUDE_PROJECT_DIR:-$PWD}}"
DIRECT_ACCESS_FILES="${DIRECT_ACCESS_FILES:-*.inc.php *.class.php}"
DIRECT_ACCESS_PATTERN="${DIRECT_ACCESS_PATTERN:-(^|[^[:alnum:]_])(die|exit)[[:space:]]*[(;]}"
DIRECT_ACCESS_LINES="${DIRECT_ACCESS_LINES:-20}"
DIRECT_ACCESS_HINT="${DIRECT_ACCESS_HINT:-}"

INPUT=$(cat)
FILE=$(jq -r '.tool_input.file_path // empty' <<< "$INPUT")
[ -n "$FILE" ] || exit 0

IN_SCOPE=0
for ROOT in $DIRECT_ACCESS_ROOTS; do
  case "$FILE" in "${ROOT%/}"/*) IN_SCOPE=1 ;; esac
done
[ "$IN_SCOPE" = 1 ] || exit 0

MATCH=0
for G in $DIRECT_ACCESS_FILES; do
  case "$FILE" in $G) MATCH=1 ;; esac
done
[ "$MATCH" = 1 ] || exit 0
[ -f "$FILE" ] || exit 0

# An invalid pattern makes grep fail (exit 2): every matching file is then flagged,
# loudly, with the pattern in the message.
if head -n "$DIRECT_ACCESS_LINES" "$FILE" | LC_ALL=C grep -qE -- "$DIRECT_ACCESS_PATTERN"; then
  exit 0
fi

MSG="Direct-access guard missing in $FILE: one of its first $DIRECT_ACCESS_LINES lines must match /$DIRECT_ACCESS_PATTERN/."
[ -n "$DIRECT_ACCESS_HINT" ] && MSG+=" Start the file with:
$DIRECT_ACCESS_HINT"
echo "$MSG" >&2
exit 2
