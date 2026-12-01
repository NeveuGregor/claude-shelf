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
# Test bench for the license-guard brick: forged Write payloads in a throwaway directory,
# clean environment. The CeCILL-style configuration shown in the README is tested as is.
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

# lic <label> <deny|pass> <payload> [VAR=value ...]: clean environment, sets OUT.
# The working directory is RUN_CWD (default: the throwaway directory).
lic() {
  local label=$1 want=$2 payload=$3 got; shift 3
  OUT=$(cd "${RUN_CWD:-$T/work}" && printf '%s' "$payload" \
    | env -i PATH="$PATH" HOME="$T/home" "$@" bash "$HERE/license_guard.sh" 2>&1)
  if grep -q '"deny"' <<< "$OUT"; then got=deny; else got=pass; fi
  if [ "$got" = "$want" ]; then ok "$label"; else ko "$label (wanted $want, got $got) :: ${OUT:0:140}"; fi
}
write_p() { jq -cn --arg fp "$1" --arg c "$2" '{tool_name:"Write",tool_input:{file_path:$fp,content:$c}}'; }
edit_p()  { jq -cn --arg fp "$1" --arg c "$2" '{tool_name:"Edit",tool_input:{file_path:$fp,old_string:"a",new_string:$c}}'; }

R="$T/work/project"; mkdir -p "$R" "$R-other"
NOHDR=$'<?php\necho 1;\n'
SPDX=$'<?php\n// SPDX-License-Identifier: MIT\necho 1;\n'
CECILL=$'<?php\n/**\n * @author    Jane Doe <jane@example.org>\n * @copyright 2026 Jane Doe\n * @license   CeCILL-B Free Software License Agreement\n */\necho 1;\n'
# Same CeCILL header, but pushed below line 30.
LATE=$'<?php\n'; for _ in $(seq 1 35); do LATE+=$'// filler\n'; done; LATE+=$'// Copyright 2026 Jane Doe\n'

echo "default pattern"
lic "denies a new .php file without a header" deny "$(write_p "$R/new.php" "$NOHDR")" "LICENSE_GUARD_ROOTS=$R"
lic "accepts an SPDX header" pass "$(write_p "$R/new.php" "$SPDX")" "LICENSE_GUARD_ROOTS=$R"
lic "accepts a Copyright header" pass "$(write_p "$R/new.js" $'// Copyright 2026 Jane Doe\nconsole.log(1);\n')" "LICENSE_GUARD_ROOTS=$R"
lic "accepts a header with @license" pass "$(write_p "$R/new.php" "$CECILL")" "LICENSE_GUARD_ROOTS=$R"
lic "denies a header buried after the first 30 lines" deny "$(write_p "$R/new.php" "$LATE")" "LICENSE_GUARD_ROOTS=$R"
lic "LICENSE_GUARD_LINES widens the window" pass "$(write_p "$R/new.php" "$LATE")" "LICENSE_GUARD_ROOTS=$R" "LICENSE_GUARD_LINES=60"
echo "x" > "$R/existing.php"
lic "denies a full rewrite that drops the header" deny "$(write_p "$R/existing.php" "$NOHDR")" "LICENSE_GUARD_ROOTS=$R"
lic "denies a header-less .py by default" deny "$(write_p "$R/a.py" 'print(1)')" "LICENSE_GUARD_ROOTS=$R"
lic "denies a header-less .ts by default" deny "$(write_p "$R/a.ts" 'export {}')" "LICENSE_GUARD_ROOTS=$R"
lic "denies a header-less .vue by default" deny "$(write_p "$R/a.vue" '<template/>')" "LICENSE_GUARD_ROOTS=$R"
lic "denies a header-less .sh by default" deny "$(write_p "$R/a.sh" 'echo 1')" "LICENSE_GUARD_ROOTS=$R"
lic "the deny message names the pattern and the line window" deny "$(write_p "$R/new.php" "$NOHDR")" "LICENSE_GUARD_ROOTS=$R"
grep -q 'first 30 lines' <<< "$OUT" && grep -q 'SPDX-License-Identifier' <<< "$OUT" \
  && ok "message shows the window and the pattern" || ko "message lacks the window or the pattern :: ${OUT:0:200}"

echo "scope"
lic "ignores a file outside the roots" pass "$(write_p "$T/work/elsewhere/new.php" "$NOHDR")" "LICENSE_GUARD_ROOTS=$R"
lic "ignores a sibling directory sharing the root's prefix" pass "$(write_p "$R-other/new.php" "$NOHDR")" "LICENSE_GUARD_ROOTS=$R"
lic "ignores an extension that is not listed (.md)" pass "$(write_p "$R/notes.md" 'no header')" "LICENSE_GUARD_ROOTS=$R"
lic "does not check Edit, only Write" pass "$(edit_p "$R/existing.php" 'x')" "LICENSE_GUARD_ROOTS=$R"
lic "ignores a payload without file_path" pass '{"tool_name":"Write","tool_input":{"content":"x"}}' "LICENSE_GUARD_ROOTS=$R"
lic "covers the second root of a list" deny "$(write_p "$R/new.php" "$NOHDR")" "LICENSE_GUARD_ROOTS=$T/work/elsewhere $R"
lic "accepts a root written with a trailing slash" deny "$(write_p "$R/new.php" "$NOHDR")" "LICENSE_GUARD_ROOTS=$R/"
RUN_CWD=$R lic "default scope: the current directory when nothing is set" deny "$(write_p "$R/new.php" "$NOHDR")"
lic "default scope: CLAUDE_PROJECT_DIR when LICENSE_GUARD_ROOTS is unset" deny "$(write_p "$R/new.php" "$NOHDR")" "CLAUDE_PROJECT_DIR=$R"
lic "LICENSE_GUARD_EXT narrows the extensions (.rs only)" pass "$(write_p "$R/new.php" "$NOHDR")" "LICENSE_GUARD_ROOTS=$R" "LICENSE_GUARD_EXT=rs"
lic "LICENSE_GUARD_EXT extends the extensions (.rs)" deny "$(write_p "$R/new.rs" 'fn main() {}')" "LICENSE_GUARD_ROOTS=$R" "LICENSE_GUARD_EXT=rs"

echo "CeCILL-style configuration (as in the README)"
CE=("LICENSE_GUARD_ROOTS=$R" 'LICENSE_GUARD_EXT=php js ts' 'LICENSE_GUARD_PATTERN=@license[[:space:]]+CeCILL-B' 'LICENSE_GUARD_HINT=/**
 * @author    Your Name <you@example.org>
 * @copyright 2026 Your Name
 * @license   CeCILL-B Free Software License Agreement
 */')
lic "accepts a CeCILL-B header" pass "$(write_p "$R/new.php" "$CECILL")" "${CE[@]}"
lic "denies a SPDX-only header when CeCILL-B is required" deny "$(write_p "$R/new.php" "$SPDX")" "${CE[@]}"
grep -q '@license   CeCILL-B' <<< "$OUT" && grep -q 'Add at the top of the file' <<< "$OUT" \
  && ok "the hint is shown in the deny message" || ko "the hint is missing from the deny message :: ${OUT:0:200}"
lic "denies a different license when CeCILL-B is required" deny "$(write_p "$R/new.js" $'/* @license MIT */\n')" "${CE[@]}"

echo "bad configuration"
lic "an invalid pattern denies loudly instead of letting everything through" deny "$(write_p "$R/new.php" "$SPDX")" "LICENSE_GUARD_ROOTS=$R" 'LICENSE_GUARD_PATTERN=[unclosed'

echo "Result: $PASS OK, $FAIL failure(s)"
[ "$FAIL" -eq 0 ]
