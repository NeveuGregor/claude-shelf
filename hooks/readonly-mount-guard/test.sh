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
# Liveness test for readonly_mount_guard.sh. The hook reads text only and never touches
# the disk: most cases run against a throwaway root whose name carries a regex
# metacharacter (.), a few against the default root, to prove the default is live.
#
# Usage: bash test.sh
# Exit code: 0 if everything passes, 1 otherwise.

set -u

HERE=$(cd "$(dirname "$0")" && pwd)
command -v jq >/dev/null 2>&1 || { echo "jq is required." >&2; exit 1; }

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
PASS=0; FAIL=0
R="$T/www.root"          # throwaway mount root
D="/var/www/html"        # default mount root, never written: payloads are text only

# check <label> <expected exit> <payload> [VAR=value ...]; sets OUT (stderr + stdout)
check() {
  local label=$1 expected=$2 payload=$3 rc
  shift 3
  OUT=$(printf '%s' "$payload" | env -i PATH="$PATH" HOME="$T" "$@" bash "$HERE/readonly_mount_guard.sh" 2>&1)
  rc=$?
  if [ "$rc" -eq "$expected" ]; then
    echo "  OK  $label"; PASS=$((PASS+1))
  else
    echo "  KO  $label (expected exit $expected, got $rc) :: ${OUT:0:160}"; FAIL=$((FAIL+1))
  fi
}
edit() { jq -cn --arg t "$1" --arg f "$2" '{tool_name:$t,tool_input:{file_path:$f}}'; }
bash_payload() { jq -cn --arg c "$1" '{tool_name:"Bash",tool_input:{command:$c}}'; }
# case_ <expected exit> <command>, against the throwaway root
case_() { check "exit $1 on [${2//$'\n'/⏎}]" "$1" "$(bash_payload "$2")" "READONLY_MOUNT_ROOT=$R"; }

echo "default root (/var/www/html)"
check "Write under the default root refused" 2 "$(edit Write "$D/app/test.php")"
check "Bash write under the default root refused" 2 "$(bash_payload "cp a $D/app/b")"
check "plain read of the default root tolerated" 0 "$(bash_payload "cat $D/app/test.php")"

echo "edit tools"
check "Write refused, no mapping" 2 "$(edit Write "$R/other/x.php")" "READONLY_MOUNT_ROOT=$R"
check "Edit refused and the mapped checkout path suggested" 2 "$(edit Edit "$R/app/sub/x.php")" \
  "READONLY_MOUNT_ROOT=$R" "READONLY_MOUNT_MAP=$R/app=$T/src/app"
if grep -qF "$T/src/app/sub/x.php" <<< "$OUT"; then
  echo "  OK  the suggestion is the exact checkout path"; PASS=$((PASS+1))
else
  echo "  KO  the suggestion is not the exact checkout path :: ${OUT:0:200}"; FAIL=$((FAIL+1))
fi
check "unmapped path still refused when a map is set" 2 "$(edit MultiEdit "$R/other/x.php")" \
  "READONLY_MOUNT_ROOT=$R" "READONLY_MOUNT_MAP=$R/app=$T/src/app"
grep -q "No checkout is mapped" <<< "$OUT" \
  && { echo "  OK  the unmapped refusal says so"; PASS=$((PASS+1)); } \
  || { echo "  KO  the unmapped refusal does not say so :: ${OUT:0:200}"; FAIL=$((FAIL+1)); }
check "NotebookEdit through notebook_path refused" 2 \
  "$(jq -cn --arg f "$R/app/n.ipynb" '{tool_name:"NotebookEdit",tool_input:{notebook_path:$f}}')" "READONLY_MOUNT_ROOT=$R"
check "root given with a trailing slash" 2 "$(edit Write "$R/x.php")" "READONLY_MOUNT_ROOT=$R/"
check "Write outside the root allowed" 0 "$(edit Write "$T/src/app/x.php")" "READONLY_MOUNT_ROOT=$R"
check "prefix sibling of the root allowed" 0 "$(edit Write "${R}x/x.php")" "READONLY_MOUNT_ROOT=$R"

echo "Bash writes refused: find that runs or deletes, substitution, xargs, rg --pre, tree -o"
case_ 2 "find $R/app -name x.tmp -delete"
case_ 2 "find $R/app -name x -exec rm {} \\;"
case_ 2 "ls \$(rm $R/app/x)"
case_ 2 "find $R/app -name x | xargs rm"
case_ 2 "ls $R/app 2>&1 | xargs rm"
case_ 2 "rg --pre ./x foo $R/app"
case_ 2 "tree -o $R/app/x.txt $R/app"

echo "Bash writes refused: split safeguards (open quote, multi-line segment), redirection, cd"
case_ 2 "ls \"$R/app; rm -rf $R/app"
case_ 2 $'rm -rf "/tmp/a\nls " '"$R/app"
case_ 2 "cat $R/app/a >| $R/app/b"
case_ 2 "rm \$(find $R/app -name x)"
case_ 2 "cd $R && rm x"
case_ 2 "cp a $R/app/b"

echo "Bash reads tolerated"
case_ 0 "findmnt -T $R/app"
case_ 0 "grep -E \"foo|bar\" $R/app/index.php"
case_ 0 "grep \"a\\|$R\\|b\" f"
case_ 0 "ls -la $R/app 2>&1 | head -3"
case_ 0 "cat \$(find $R/app -name x.php)"
case_ 0 "rm -rf $T/elsewhere"

echo "Result: $PASS OK, $FAIL failure(s)"
[ "$FAIL" -eq 0 ]
