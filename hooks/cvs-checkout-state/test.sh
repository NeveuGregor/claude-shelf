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
# Test bench for the cvs-checkout-state brick: a fake checkout, one CVS/Entries line per
# case. Dates are written literally in the CVS format (one-digit day padded with a space)
# and set with touch in UTC, so the test depends neither on the day nor on the time zone.
#
# Usage: bash test.sh
# Exit code: 0 if everything passes, 1 otherwise.

set -u

HERE=$(cd "$(dirname "$0")" && pwd)
for tool in jq perl; do
  command -v "$tool" >/dev/null 2>&1 || { echo "$tool is required." >&2; exit 1; }
done

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/home" "$T/work"
PASS=0; FAIL=0

ok() { echo "  OK  $1"; PASS=$((PASS+1)); }
ko() { echo "  KO  $1"; FAIL=$((FAIL+1)); }

# state [VAR=value ...]: clean environment, sets OUT (raw hook output) and CTX
# (additionalContext). The working directory is RUN_CWD (default: the throwaway directory).
state() {
  OUT=$(cd "${RUN_CWD:-$T/work}" && echo '{"source":"startup"}' \
    | env -i PATH="$PATH" HOME="$T/home" "$@" bash "$HERE/cvs_checkout_state.sh" 2>&1)
  CTX=$(jq -r '.hookSpecificOutput.additionalContext // empty' <<< "$OUT" 2>/dev/null)
}
silent()  { if [ -z "$OUT" ]; then ok "$1"; else ko "$1 :: ${OUT:0:140}"; fi; }
reports() { if grep -qF -- "$2" <<< "$CTX"; then ok "$1"; else ko "$1 :: ${CTX:0:200}"; fi; }
absent()  { if [ -n "$CTX" ] && ! grep -qF -- "$2" <<< "$CTX"; then ok "$1"; else ko "$1 :: ${CTX:0:200}"; fi; }

CO="$T/checkout/proj"; OLD="Mon Jan  5 10:00:00 2026"
mkdir -p "$CO/CVS" "$CO/gen/CVS"
for f in clean modif conflict resolved merge added "a b"; do echo "$f" > "$CO/$f.php"; done
echo bundle > "$CO/gen/app.js"
touch -d '2026-01-05 10:00:00 UTC' "$CO/clean.php" "$CO/conflict.php"
printf '/clean.php/1.1/%s//\n' "$OLD" > "$CO/CVS/Entries"
printf '/app.js/1.1/%s//\n' "$OLD" > "$CO/gen/CVS/Entries"

echo "clean checkout"
state "CVS_STATE_ROOTS=$CO" 'CVS_STATE_IGNORE=/gen/.*\.js$'
silent "silent on a clean checkout (generated file ignored by CVS_STATE_IGNORE)"
state "CVS_STATE_ROOTS=$CO"
reports "without CVS_STATE_IGNORE the rewritten generated file is reported" "modified: gen/app.js"

echo "dirty checkout"
{ printf '/modif.php/1.2/%s//\n' "$OLD"
  printf '/conflict.php/1.3/Result of merge+%s//\n' "$OLD"
  printf '/resolved.php/1.3/Result of merge+%s//\n' "$OLD"
  printf '/merge.php/1.3/Result of merge//\n'
  printf '/a b.php/1.1/%s//\n' "$OLD"
  printf '/added.php/0/dummy timestamp//\n'
  printf '/gone.php/-1.4/%s//\n' "$OLD"
  printf '/lost.php/1.1/%s//\n' "$OLD"; } >> "$CO/CVS/Entries"
state "CVS_STATE_ROOTS=$CO" 'CVS_STATE_IGNORE=/gen/.*\.js$'
[ "$(jq -r '.hookSpecificOutput.hookEventName' <<< "$OUT" 2>/dev/null)" = SessionStart ] \
  && ok "output is a SessionStart additionalContext JSON" || ko "output is not a SessionStart JSON :: ${OUT:0:140}"
reports "reports a file whose date differs from the recorded one" "  modified: modif.php"
reports "reports a conflict (Result of merge+date, date unchanged)" "  conflict: conflict.php"
reports "a conflict touched since is reported as modified" "  modified: resolved.php"
reports "reports Result of merge without a date as modified" "  modified: merge.php"
reports "reports a name with a space" "  modified: a b.php"
reports "reports an added file (revision 0)" "  added: added.php"
reports "reports a removed file (negative revision)" "  removed: gone.php"
reports "reports a file missing from disk" "  deleted: lost.php"
absent  "stays quiet about the clean file among the others" "clean.php"
absent  "the ignored generated file is not listed" "app.js"
if grep -q '^\[CVS checkout\].*1 conflict' <<< "$(jq -r '.systemMessage' <<< "$OUT")"; then
  ok "the systemMessage summarises the counts"
else
  ko "the systemMessage lacks the summary :: $(jq -r '.systemMessage' <<< "$OUT")"
fi
[ "$(echo "$CTX" | head -n 1 | grep -c 'no cvs command')" = 1 ] \
  && ok "the context says no cvs command was run" || ko "the context header is missing"

echo "roots"
ln -s "$CO" "$T/checkout/link"
state "CVS_STATE_ROOTS=$CO//"
reports "reads a root ending with slashes" "  modified: modif.php"
state "CVS_STATE_ROOTS=$T/checkout/link"
reports "reads a root given as a symbolic link" "  modified: modif.php"
state "CVS_STATE_ROOTS=$T/checkout/missing"
silent "silent when the root does not exist"
mkdir -p "$T/checkout/plain"
state "CVS_STATE_ROOTS=$T/checkout/plain"
silent "silent on a directory that is not a CVS checkout"
state "CVS_STATE_ROOTS=$T/checkout/plain $CO"
reports "reads every root of a list" "  modified: modif.php"
state "CLAUDE_PROJECT_DIR=$CO"
reports "default scope: CLAUDE_PROJECT_DIR when CVS_STATE_ROOTS is unset" "  modified: modif.php"
RUN_CWD=$CO state
reports "default scope: the current directory when nothing is set" "  modified: modif.php"

echo "cap"
BIG="$T/checkout/big"; mkdir -p "$BIG/CVS"
for i in $(seq -w 1 25); do echo x > "$BIG/f$i.php"; printf '/f%s.php/1.1/%s//\n' "$i" "$OLD" >> "$BIG/CVS/Entries"; done
state "CVS_STATE_ROOTS=$BIG"
reports "the list is capped at 20 and says how many are left" "... and 5 more"
reports "the counts stay exact" "25 modified"

echo "Result: $PASS OK, $FAIL failure(s)"
[ "$FAIL" -eq 0 ]
