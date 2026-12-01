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
# PreToolUse edit tools + Bash: refuses any change under a read-only mounted view (the
# web server's document root, an overlay or bind mount of a checkout). A change made
# there never reaches the checkout: it is lost or silently diverges (real incident).
# Plain reads are tolerated: looking at the mounted view is legitimate.

READONLY_MOUNT_ROOT="${READONLY_MOUNT_ROOT:-/var/www/html}"
# Space-separated mount=checkout pairs, to suggest the path to edit instead,
# e.g. "/var/www/html/app=$HOME/src/app".
READONLY_MOUNT_MAP="${READONLY_MOUNT_MAP:-}"

set -f   # map entries are words, never globs

ROOT=${READONLY_MOUNT_ROOT%/}
ROOT_RE=$(sed 's/[][\.*^$+?(){}|]/\\&/g' <<< "$ROOT")
HINT="make changes in the checkout instead"
[ -n "$READONLY_MOUNT_MAP" ] && HINT="$HINT (READONLY_MOUNT_MAP: $READONLY_MOUNT_MAP)"

INPUT=$(cat)
TOOL=$(jq -r '.tool_name // empty' <<< "$INPUT")

deny() {
  printf '%s\n' "$1" >&2
  exit 2
}

# Checkout path matching a file of the mounted view, from READONLY_MOUNT_MAP; empty if
# no pair covers it.
equivalent() {
  local pair mnt co
  for pair in $READONLY_MOUNT_MAP; do
    mnt=${pair%%=*} co=${pair#*=}
    mnt=${mnt%/} co=${co%/} co=${co/#\~/$HOME}
    case "$1" in "$mnt"|"$mnt"/*) printf '%s' "$co${1#"$mnt"}"; return ;; esac
  done
}

# Splits the command into segments, separated by NUL, each prefixed with "|" if it
# receives a pipe, ";" otherwise. The redirections 2>&1, &> and >| do not cut.
# Default mode: quotes and escapes are honoured, and a quote left open yields the
# segment "!". Raw mode: every separator cuts, inside quotes too. Sub mode: raw, and
# also cuts on ( ) and backquote.
segments() {
  # In awk, byte by byte, and the command goes through the environment: awk -v would
  # interpret its backslashes. A bash loop over ${s:i:1} copies the string at every
  # character: 16 s for 20,000 characters, at the risk of the hook timeout.
  CMD_SEG=$1 LC_ALL=C awk -v mode="$2" '
    BEGIN {
      s = ENVIRON["CMD_SEG"]; n = length(s); q = ""; seg = ""; sep = ";"
      for (i = 1; i <= n; i++) {
        c = substr(s, i, 1); nx = substr(s, i + 1, 1); pv = i > 1 ? substr(s, i - 1, 1) : ""
        cut = ""
        if (mode == "") {
          if (q != "") {
            seg = seg c
            if (c == q) q = ""
            else if (q == "\"" && c == "\\") { seg = seg nx; i++ }
            continue
          }
          if (c == "\047" || c == "\"") q = c
          else if (c == "\\") { seg = seg c nx; i++; continue }
        }
        if (c == "|") {
          if (nx == "|") { cut = ";"; i++ }
          else if (pv != ">") { cut = "|"; if (nx == "&") i++ }
        } else if (c == "&") {
          if (nx == "&") { cut = ";"; i++ }
          else if (nx != ">" && pv != ">" && pv != "<") cut = ";"
        } else if (c == ";" || c == "\n") cut = ";"
        else if (mode == "sub" && (c == "(" || c == ")" || c == "`")) cut = ";"
        if (cut != "") { printf "%s%s%c", sep, seg, 0; seg = ""; sep = cut }
        else seg = seg c
      }
      if (q != "") printf "!%c", 0
      printf "%s%s%c", sep, seg, 0
    }'
}

# Allow-list of read-only verbs. `cd` is deliberately ABSENT: tolerating it would let
# the following segments out of the guard's sight (`cd <mount> && rm -rf x` no
# longer names the path). Absolute paths, then.
READ_VERBS="ls|cat|less|more|head|tail|diff|grep|egrep|fgrep|rg|find|findmnt|stat|file|md5sum|sha1sum|sha256sum|wc|tree|readlink|realpath|du|df|basename|dirname"
# What a segment may do with the stream it receives from a read of the view: no
# xargs, sh, sed nor awk, which would turn it into commands (`find … | xargs rm`).
FILTERS="$READ_VERBS|sort|uniq|cut|tr|nl|column|fold|rev|tac|jq"

# Judges the segments read on stdin. A segment is tracked if it names the mounted
# view, or if it receives through a pipe the stream of a tracked segment.
judge() {
  local rec sep seg nu tracked=0
  while IFS= read -r -d '' rec; do
    [ "$rec" = '!' ] && deny "Command touching $ROOT refused: a quote is left open, the split is not reliable."
    sep=${rec:0:1} seg=${rec:1}
    if [[ $seg == *"$ROOT"* ]]; then
      # A redirection TO the mounted view is a write, whatever the verb: this test
      # therefore runs BEFORE any redirection is stripped.
      grep -qE ">>?\\|?[[:space:]]*[^[:space:]]*$ROOT_RE" <<< "$seg" && REFUSED=$seg && return
      VERBS=$READ_VERBS
    elif [ "$sep" = '|' ] && [ "$tracked" = 1 ]; then
      VERBS=$FILTERS
    else
      tracked=0
      continue
    fi
    tracked=1
    # Other redirections (/dev/null, a log…) are stripped before identifying the verb,
    # since they do not touch the mounted view.
    nu=$(sed -E 's/[0-9]*[&]?>>?\|?[[:space:]]*[^[:space:]]+//g' <<< "$seg")
    # Anchored on the start of the SEGMENT, not of each line: `rm -rf "/tmp/a⏎ls " <view>`
    # carries a line that starts with ls.
    [[ $nu =~ ^[[:space:]]*($VERBS)([[:space:]]|$) ]] || { REFUSED=$seg; return; }
  done
}

case "$TOOL" in
  Edit|Write|MultiEdit|NotebookEdit)
    FILE=$(jq -r '.tool_input.file_path // .tool_input.notebook_path // empty' <<< "$INPUT")
    case "$FILE" in
      "$ROOT"|"$ROOT"/*)
        EQUIV=$(equivalent "$FILE")
        if [ -n "$EQUIV" ]; then
          deny "Change refused under the read-only mount $ROOT (lost, or diverging from the checkout). Work on the matching path: $EQUIV"
        fi
        deny "Change refused under the read-only mount $ROOT (lost, or diverging from the checkout). No checkout is mapped for this path (READONLY_MOUNT_MAP): edit the matching file in your checkout."
        ;;
    esac
    ;;
  Bash)
    CMD=$(jq -r '.tool_input.command // empty' <<< "$INPUT")
    if [[ $CMD == *"$ROOT"* ]]; then
      # Some allow-listed verbs write or execute with certain options: find
      # -delete/-exec…, rg --pre, tree -o/-R. Judged on the whole command, because the
      # `\;` of -exec cut the segment.
      if { grep -qE '(^|[^[:alnum:]_.-])find[[:space:]]' <<< "$CMD" \
          && grep -qE '[[:space:]]-(delete|exec|execdir|ok|okdir|fprint|fprint0|fprintf|fls)([[:space:]]|$)' <<< "$CMD"; } \
        || { grep -qE '(^|[^[:alnum:]_.-])rg[[:space:]]' <<< "$CMD" && grep -qE '[[:space:]]--pre([=[:space:]]|$)' <<< "$CMD"; } \
        || { grep -qE '(^|[^[:alnum:]_.-])tree[[:space:]]' <<< "$CMD" && grep -qE '[[:space:]]-[^-[:space:]]*[oR]' <<< "$CMD"; }; then
        deny "Command touching $ROOT refused: find -delete/-exec/-ok/-fprint, rg --pre and tree -o/-R write or execute. To change files, $HINT."
      fi

      # Judged SEGMENT by SEGMENT, and only those that name the mounted view.
      #
      # Requiring the whole command to be free of ">", ";" and "|" would refuse
      # `ls <view> 2>/dev/null`, while an error redirection writes nothing in the
      # watched tree (real false positive: it blocked finding out what was mounted).
      #
      # Split outside quotes (`grep -E "a|b" <view>` is not a pipe), unless the command
      # carries a substitution: it runs even inside double quotes, and nesting defeats
      # quote tracking. The raw text is then split twice: without cutting the
      # substitution, so that `rm $(find <view>)` stays one segment, then cutting it,
      # to judge `ls $(rm <view>)` from the inside.
      REFUSED=""
      if [[ $CMD == *'$('* || $CMD == *'`'* || $CMD == *'<('* || $CMD == *'>('* ]]; then
        judge < <(segments "$CMD" raw)
        [ -z "$REFUSED" ] && judge < <(segments "$CMD" sub)
      else
        judge < <(segments "$CMD")
      fi

      if [ -n "$REFUSED" ]; then
        deny "Command touching $ROOT refused (only plain reads are tolerated). Offending segment: ${REFUSED# } — to change files, $HINT."
      fi
    fi
    ;;
esac

exit 0
