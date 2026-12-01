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
# Stop: encoding check of the files under ISO_GUARD_ROOTS modified since the previous
# Stop, whatever the tool. iso_pre.sh and iso_post.sh only read tool_input.file_path: a
# write through Bash (sed -i, a redirection, iconv, a conversion script) escapes them.
# Here, a find -newer over the roots, then two signs:
# - U+FFFD: ISO bytes replaced at write time, certain corruption;
# - mixed encoding: a file that is invalid UTF-8 but holds UTF-8 sequences, typically
#   UTF-8 text inserted into an ISO-8859-1 file. May predate the turn: the message asks
#   to check.
# A file whose date is still the one in CVS/Entries is skipped: it comes straight from an
# update (CVS checkouts only; elsewhere there is no CVS/Entries and nothing is skipped).
# U+FFFD is not searched in files matching ISO_GUARD_EXCLUDE (bundles that legitimately
# contain it).
# Marker: ${TMPDIR:-/tmp}/claude-iso-stop-<session>, touched at every Stop. At the first
# Stop of a session it starts from the key the optional canary hook drops at session
# start (CANARY_HANDOFF_DIR/.key-<session>), otherwise from one hour ago.

set -f   # the lists below hold paths and globs: never expand them against the disk
ISO_GUARD_ROOTS="${ISO_GUARD_ROOTS:-${CLAUDE_PROJECT_DIR:-$PWD}}"
ISO_GUARD_EXCLUDE="${ISO_GUARD_EXCLUDE:-}"
CANARY_HANDOFF_DIR="${CANARY_HANDOFF_DIR:-$HOME/.local/state/claude-canary}"

INPUT=$(cat)
# Anti-loop: the continuation this hook triggers does not run the check again.
[ "$(jq -r '.stop_hook_active // false' <<< "$INPUT")" = "true" ] && exit 0
SID=$(jq -r '.session_id // "nosession"' <<< "$INPUT")

MARK="${TMPDIR:-/tmp}/claude-iso-stop-$SID"
if [ ! -e "$MARK" ]; then
  KEY="$CANARY_HANDOFF_DIR/.key-$SID"
  if [ -e "$KEY" ]; then touch -r "$KEY" "$MARK"; else touch -d '-1 hour' "$MARK"; fi
fi
# Marker of the next Stop, taken before the find: a write during the scan is seen next time.
NEXT=$(mktemp)

# True when the U+FFFD of $1 may come from this turn: file outside CVS, or a line added
# according to cvs diff that contains one. False when U+FFFD is already in the revision
# (the "(c)" sign of old headers) or when the file was touched without change. cvs
# unreachable: true, so it is reported. -N: a file added (cvs add) but not committed has
# no revision, without -N its diff would be empty and U+FFFD would slip through. Only cvs
# call of the hook, reserved for files that are already suspect.
fffd_added() {
  local F=$1 D RC
  grep -q -F "/${F##*/}/" "${F%/*}/CVS/Entries" 2>/dev/null || return 0
  D=$(cd "${F%/*}" && timeout 20 cvs -Q diff -N "${F##*/}" 2>/dev/null); RC=$?
  [ "$RC" -gt 1 ] && return 0
  LC_ALL=C grep '^>' <<< "$D" | LC_ALL=C grep -q $'\xef\xbf\xbd'
}

ROOTS=()
for R in $ISO_GUARD_ROOTS; do [ -d "$R" ] && ROOTS+=("$R"); done

REPORT=""
if [ ${#ROOTS[@]} -gt 0 ]; then
  while IFS= read -r -d '' F; do
    # File as checked out of CVS (date equal to the one in CVS/Entries): an update or a
    # checkout wrote it, not this turn. Disk only here; cvs diff only comes afterwards,
    # for a file that contains U+FFFD (fffd_added).
    E=$(grep -m1 -F "/${F##*/}/" "${F%/*}/CVS/Entries" 2>/dev/null | cut -d/ -f4)
    [ -n "$E" ] && [ "$E" = "$(LC_ALL=C TZ=UTC date -r "$F" '+%a %b %e %H:%M:%S %Y')" ] && continue
    EXCLUDED=0
    for G in $ISO_GUARD_EXCLUDE; do
      case "$F" in $G) EXCLUDED=1 ;; esac
    done
    if [ "$EXCLUDED" = 0 ] && LC_ALL=C grep -q $'\xef\xbf\xbd' "$F" && fffd_added "$F"; then
      REPORT+="- $F: U+FFFD (ISO bytes lost)"$'\n'
    elif ! iconv -f UTF-8 -t UTF-8 "$F" >/dev/null 2>&1 \
         && LC_ALL=C grep -qP '[\xc2-\xdf][\x80-\xbf]|[\xe0-\xef][\x80-\xbf]{2}' "$F"; then
      REPORT+="- $F: mixed encoding (UTF-8 sequences in a file that is not UTF-8) - check whether this turn introduced it"$'\n'
    fi
  done < <(find -H "${ROOTS[@]}" \( -name CVS -o -name .git -o -name vendor -o -name node_modules -o -name .claude \) -prune \
             -o -type f -newer "$MARK" \( -name '*.php' -o -name '*.js' -o -name '*.xml' -o -name '*.html' \
             -o -name '*.tpl' -o -name '*.css' -o -name '*.txt' \) -print0 2>/dev/null)
fi
mv "$NEXT" "$MARK"

[ -z "$REPORT" ] && exit 0
printf "POSSIBLE ENCODING CORRUPTION in files modified during this turn:\n%sSTOP modifying these files and tell the user - restore them from version control if the corruption is confirmed.\n" "$REPORT" >&2
exit 2
