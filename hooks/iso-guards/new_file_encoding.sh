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
# PostToolUse (Write): converts to ISO-8859-1 a file that Write has just created under
# ISO_GUARD_ROOTS, when its extension is in ISO_GUARD_NEW_EXT (default: php) or when it
# is a .xml whose first line declares encoding="iso-8859-1". The encodings mod ignores
# files that do not exist yet: without this hook, a new file stays in UTF-8 and nobody
# reports it (valid UTF-8).
# Idea and first version: the new_file_encoding.sh hook by Quentin (@dev-quentin), reused here with the
# roots variable of this brick and without silent loss.
# An existing file is never touched: the mod puts it back in ISO-8859-1 itself.
# The iso-edit working copies stay in UTF-8 (out of scope here): its save step converts
# them back.
# A character with no ISO-8859-1 equivalent is transliterated by iconv (an em dash becomes
# --, the euro sign becomes EUR), and exit 2 lists the lines so Claude can fix them. The
# modification time is preserved: a file rewritten after Write would make the next Edit
# fail ("modified since read").

set -f   # the lists below hold paths and extensions: never expand them against the disk
ISO_GUARD_ROOTS="${ISO_GUARD_ROOTS:-${CLAUDE_PROJECT_DIR:-$PWD}}"
ISO_GUARD_NEW_EXT="${ISO_GUARD_NEW_EXT:-php}"
RTK=""; command -v rtk >/dev/null 2>&1 && RTK=rtk

INPUT=$(cat)
FILE=$(jq -r '.tool_input.file_path // empty' <<< "$INPUT")
[ -n "$FILE" ] || exit 0

IN_SCOPE=0
for ROOT in $ISO_GUARD_ROOTS; do
  case "$FILE" in "${ROOT%/}"/*) IN_SCOPE=1 ;; esac
done
[ "$IN_SCOPE" = 1 ] || exit 0

[ -f "$FILE" ] || exit 0
[ "$(jq -r '.tool_response.type // empty' <<< "$INPUT")" = "create" ] || exit 0

CONVERT=0
case "$FILE" in
  *.xml) head -n 1 "$FILE" | grep -qi 'encoding="iso-8859-1"' && CONVERT=1 ;;
esac
for E in $ISO_GUARD_NEW_EXT; do
  case "$FILE" in *."$E") CONVERT=1 ;; esac
done
[ "$CONVERT" = 1 ] || exit 0

# Only UTF-8 gets converted: us-ascii and ISO-8859-1 are already right.
[ "$($RTK file -b --mime-encoding "$FILE")" = "utf-8" ] || exit 0

LOSSY=$(LC_ALL=C.UTF-8 grep -nP '[^\x00-\x{FF}]' "$FILE" | head -10)

TMP=$(mktemp) || exit 1
if ! iconv -f UTF-8 -t ISO-8859-1//TRANSLIT "$FILE" -o "$TMP" 2>/dev/null; then
  rm -f "$TMP"
  echo "$FILE: UTF-8 to ISO-8859-1 conversion impossible, file left in UTF-8. Remove the characters outside ISO-8859-1, then write the file again:" >&2
  echo "$LOSSY" >&2
  exit 2
fi
touch -r "$FILE" "$TMP"
cat "$TMP" > "$FILE" && touch -r "$TMP" "$FILE"
rm -f "$TMP"

if [ -n "$LOSSY" ]; then
  echo "$FILE: converted to ISO-8859-1, but characters with no equivalent were transliterated by iconv (an em dash became --, the euro sign became EUR, an emoji became ASCII). Lines concerned:" >&2
  echo "$LOSSY" >&2
  exit 2
fi
exit 0
