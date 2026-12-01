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
# PreToolUse (Edit/Write/MultiEdit): denies two things on files under ISO_GUARD_ROOTS
# (and under the iso-edit skill's working-copy directory):
# 1. U+FFFD in the text to write. Read renders the accents of an ISO-8859-1 file as
#    U+FFFD; the encodings mod would encode them as "?", and without it the write would
#    lose them. Denied when the text written holds more U+FFFD than the text replaced
#    (Edit) or than the current file (Write): a U+FFFD already present in a UTF-8 file
#    may be kept. Also denied: an old_string with U+FFFD that is absent from the file,
#    because Edit would find nothing. Files matching ISO_GUARD_EXCLUDE skip this check.
#    This deny also works with the mod loaded: hooks run during the tool, with the file
#    already converted to UTF-8, and a deny restores the ISO file byte for byte.
# 2. An existing ISO-8859-1 file holding non-ASCII bytes: the Edit tool used to replace
#    those bytes with U+FFFD silently (real incident). Observed on Claude Code 2.1.316:
#    Edit and Write refuse a non-UTF-8 file themselves, before user PreToolUse hooks run,
#    so this deny no longer fires, and the mod already sees the file as UTF-8. Kept for
#    sessions where the mod is not loaded.
# Limit: for MultiEdit only check 2 applies (check 1 reads new_string / content).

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

EXCLUDED=0
for G in $ISO_GUARD_EXCLUDE; do
  case "$FILE" in $G) EXCLUDED=1 ;; esac
done

REASON=""
SKILL_CMD="bash ~/.claude/skills/iso-edit/scripts/edit_iso.sh open $FILE"

if [ "$EXCLUDED" = 0 ]; then
  FFFD=$'\xef\xbf\xbd'
  NEW=$(jq -r '.tool_input.new_string // .tool_input.content // empty' <<< "$INPUT")
  OLD=$(jq -r '.tool_input.old_string // empty' <<< "$INPUT")
  N_NEW=$(LC_ALL=C grep -oF "$FFFD" <<< "$NEW" | wc -l)
  N_OLD=$(LC_ALL=C grep -oF "$FFFD" <<< "$OLD" | wc -l)
  N_FILE=0
  [ -f "$FILE" ] && N_FILE=$(LC_ALL=C grep -oF "$FFFD" "$FILE" | wc -l)
  # Edit: the replaced text is the reference. Write: the current file.
  N_REF=$N_FILE
  [ -n "$OLD" ] && N_REF=$N_OLD
  if [ "$N_NEW" -gt "$N_REF" ]; then
    REASON="The text to write contains U+FFFD ($N_NEW occurrence(s), $N_REF in the replaced text): Read renders the accents of an ISO-8859-1 file this way, writing them back would lose them. Do not copy those characters: anchor on neighbouring ASCII text, or use the iso-edit skill if installed: $SKILL_CMD - edit the working copy it prints, then save."
  elif [ "$N_OLD" -gt 0 ] && [ "$N_FILE" -eq 0 ]; then
    REASON="old_string contains U+FFFD, which is absent from the file: Read renders the accents of an ISO-8859-1 file this way, Edit would find nothing. Anchor old_string on neighbouring ASCII text, or use the iso-edit skill if installed: $SKILL_CMD - edit the working copy it prints, then save."
  fi
fi

# Creation: nothing to corrupt in a file that does not exist yet.
if [ -z "$REASON" ] && [ -f "$FILE" ]; then
  ENC=$($RTK file -b --mime-encoding "$FILE")
  case "$ENC" in
    iso-8859-1|iso-8859-15|unknown-8bit)
      REASON="ISO-8859-1 file with non-ASCII bytes: the Edit tool would corrupt them into U+FFFD. Use the iso-edit skill if installed: $SKILL_CMD - edit the working copy it prints, then save." ;;
  esac   # us-ascii, utf-8...: no risk
fi

[ -n "$REASON" ] || exit 0

jq -n --arg r "$REASON" '{
  hookSpecificOutput: {
    hookEventName: "PreToolUse",
    permissionDecision: "deny",
    permissionDecisionReason: $r
  }
}'
