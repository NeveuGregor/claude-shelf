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
# Test bench for the direct-access-guard brick: files written in a throwaway directory,
# forged PostToolUse payloads, clean environment. The REQUEST_URI-style configuration shown in
# the README (a REQUEST_URI based guard) is tested as is.
#
# Usage: bash test.sh
# Exit code: 0 if everything passes, 1 otherwise.

set -u

HERE=$(cd "$(dirname "$0")" && pwd)
command -v jq >/dev/null 2>&1 || { echo "jq is required." >&2; exit 1; }

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/home" "$T/work"
PASS=0; FAIL=0

ok() { echo "  OK  $1"; PASS=$((PASS+1)); }
ko() { echo "  KO  $1"; FAIL=$((FAIL+1)); }

# da <label> <exit code> <file> [VAR=value ...]: clean environment, sets OUT.
# The working directory is RUN_CWD (default: the throwaway directory).
da() {
  local label=$1 want=$2 file=$3 payload rc; shift 3
  payload=$(jq -cn --arg fp "$file" '{tool_name:"Write",tool_input:{file_path:$fp}}')
  OUT=$(cd "${RUN_CWD:-$T/work}" && printf '%s' "$payload" \
    | env -i PATH="$PATH" HOME="$T/home" "$@" bash "$HERE/direct_access_guard.sh" 2>&1)
  rc=$?
  if [ "$rc" -eq "$want" ]; then ok "$label"; else ko "$label (wanted exit $want, got $rc) :: ${OUT:0:140}"; fi
}
# mk <name> <content>: file under the project root
mk() { mkdir -p "$(dirname "$R/$1")"; printf '%s' "$2" > "$R/$1"; }

R="$T/work/project"; mkdir -p "$R" "$R-other"
GUARD_URI='<?php
if (stristr($_SERVER['"'"'REQUEST_URI'"'"'], "a.inc.php")) die("no access");
class A {}
'
GUARD_DEFINED=$'<?php\ndefined(\'IN_APP\') || exit;\nclass A {}\n'
NOGUARD=$'<?php\nclass A {}\n'
LATE=$'<?php\n'; for _ in $(seq 1 25); do LATE+=$'// filler\n'; done; LATE+=$'die("no access");\n'

mk no_guard.inc.php "$NOGUARD"
mk no_guard.class.php "$NOGUARD"
mk uri.inc.php "$GUARD_URI"
mk defined.class.php "$GUARD_DEFINED"
mk entry.php "$NOGUARD"
mk late.inc.php "$LATE"
mk lib/helper.php "$NOGUARD"
cp "$R/no_guard.inc.php" "$R-other/no_guard.inc.php"

echo "default configuration"
da "flags a .inc.php file without the guard" 2 "$R/no_guard.inc.php" "DIRECT_ACCESS_ROOTS=$R"
grep -q 'Direct-access guard missing' <<< "$OUT" && grep -q 'first 20 lines' <<< "$OUT" \
  && ok "message names the file window" || ko "message lacks the window :: ${OUT:0:200}"
da "flags a .class.php file without the guard" 2 "$R/no_guard.class.php" "DIRECT_ACCESS_ROOTS=$R"
da "accepts a REQUEST_URI based guard" 0 "$R/uri.inc.php" "DIRECT_ACCESS_ROOTS=$R"
da "accepts a defined() || exit guard" 0 "$R/defined.class.php" "DIRECT_ACCESS_ROOTS=$R"
da "ignores an entry-point .php file (suffix not listed)" 0 "$R/entry.php" "DIRECT_ACCESS_ROOTS=$R"
da "flags a guard that sits below the first 20 lines" 2 "$R/late.inc.php" "DIRECT_ACCESS_ROOTS=$R"
da "DIRECT_ACCESS_LINES widens the window" 0 "$R/late.inc.php" "DIRECT_ACCESS_ROOTS=$R" "DIRECT_ACCESS_LINES=40"

echo "scope"
da "ignores a file outside the roots" 0 "$R-other/no_guard.inc.php" "DIRECT_ACCESS_ROOTS=$R"
da "ignores a missing file" 0 "$R/missing.inc.php" "DIRECT_ACCESS_ROOTS=$R"
da "covers the second root of a list" 2 "$R/no_guard.inc.php" "DIRECT_ACCESS_ROOTS=$T/work/elsewhere $R"
da "accepts a root written with a trailing slash" 2 "$R/no_guard.inc.php" "DIRECT_ACCESS_ROOTS=$R/"
RUN_CWD=$R da "default scope: the current directory when nothing is set" 2 "$R/no_guard.inc.php"
da "default scope: CLAUDE_PROJECT_DIR when DIRECT_ACCESS_ROOTS is unset" 2 "$R/no_guard.inc.php" "CLAUDE_PROJECT_DIR=$R"
da "DIRECT_ACCESS_FILES replaces the globs (lib/*.php flagged)" 2 "$R/lib/helper.php" "DIRECT_ACCESS_ROOTS=$R" "DIRECT_ACCESS_FILES=*/lib/*.php"
da "DIRECT_ACCESS_FILES replaces the globs (.inc.php no longer flagged)" 0 "$R/no_guard.inc.php" "DIRECT_ACCESS_ROOTS=$R" "DIRECT_ACCESS_FILES=*/lib/*.php"

echo "REQUEST_URI-style configuration (as in the README)"
RU=("DIRECT_ACCESS_ROOTS=$R" 'DIRECT_ACCESS_PATTERN=stristr\(\$_SERVER\['"'"'REQUEST_URI'"'"'\]' 'DIRECT_ACCESS_HINT=if (stristr($_SERVER['"'"'REQUEST_URI'"'"'], "<file name>")) die("no access");')
da "accepts the REQUEST_URI guard" 0 "$R/uri.inc.php" "${RU[@]}"
da "flags a plain die() when the REQUEST_URI guard is required" 2 "$R/late.inc.php" "${RU[@]}" "DIRECT_ACCESS_LINES=40"
grep -q 'Start the file with' <<< "$OUT" && grep -q 'stristr' <<< "$OUT" \
  && ok "the hint is shown in the message" || ko "the hint is missing from the message :: ${OUT:0:200}"
da "flags a defined() guard when the REQUEST_URI guard is required" 2 "$R/defined.class.php" "${RU[@]}"

echo "bad configuration"
da "an invalid pattern flags loudly instead of letting everything through" 2 "$R/uri.inc.php" "DIRECT_ACCESS_ROOTS=$R" 'DIRECT_ACCESS_PATTERN=[unclosed'

echo "Result: $PASS OK, $FAIL failure(s)"
[ "$FAIL" -eq 0 ]
