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
# PostToolUse (Edit/Write/MultiEdit): post-edit U+FFFD detection, the safety net behind
# iso_pre.sh. Still useful with Claude Code's own refusal of non-UTF-8 files (observed
# on 2.1.316): Read renders the accents of an ISO file as U+FFFD, and a U+FFFD copied
# from there into a UTF-8 file is refused by nobody else.

set -f   # the lists below hold paths and globs: never expand them against the disk
ISO_GUARD_ROOTS="${ISO_GUARD_ROOTS:-${CLAUDE_PROJECT_DIR:-$PWD}}"
ISO_GUARD_EXCLUDE="${ISO_GUARD_EXCLUDE:-}"
ISO_GUARD_EDIT_DIR="${ISO_GUARD_EDIT_DIR:-/tmp/iso-edit}"
RTK=""; command -v rtk >/dev/null 2>&1 && RTK=rtk

INPUT=$(cat)
FILE=$(jq -r '.tool_input.file_path // empty' <<< "$INPUT")
[ -n "$FILE" ] || exit 0

IN_SCOPE=0
case "$FILE" in "${ISO_GUARD_EDIT_DIR%/}"/*) IN_SCOPE=1 ;; esac
for ROOT in $ISO_GUARD_ROOTS; do
  case "$FILE" in "${ROOT%/}"/*) IN_SCOPE=1 ;; esac
done
[ "$IN_SCOPE" = 1 ] || exit 0

for G in $ISO_GUARD_EXCLUDE; do
  case "$FILE" in $G) exit 0 ;; esac
done

[ -f "$FILE" ] || exit 0

N=$($RTK grep -c $'\xef\xbf\xbd' "$FILE" 2>/dev/null || true)
if [ "${N:-0}" -gt 0 ]; then
  echo "CORRUPTION DETECTED: $N line(s) of $FILE contain U+FFFD (ISO bytes lost). STOP editing this file immediately and tell the user - it must be restored from version control or a backup." >&2
  exit 2
fi
exit 0
