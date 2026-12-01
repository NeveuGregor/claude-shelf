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
# Liveness test for cvs_guard.sh: feeds it the CVS writes it must refuse (direct,
# indirect, hidden behind options) and the reads it must let through.
#
# Usage: bash test.sh
# Exit code: 0 if everything passes, 1 otherwise.

set -u

HERE=$(cd "$(dirname "$0")" && pwd)
command -v jq >/dev/null 2>&1 || { echo "jq is required." >&2; exit 1; }

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
PASS=0; FAIL=0

# case_ <expected exit> <command>: Bash payload encoded by jq. A hand-written \| is
# invalid JSON: jq fails, the command read is empty and the guard exits 0 for the
# wrong reason.
case_() {
  local expected=$1 cmd=$2 out rc label="exit $1 on [${2//$'\n'/⏎}]"
  out=$(jq -cn --arg c "$cmd" '{tool_name:"Bash",tool_input:{command:$c}}' \
    | env -i PATH="$PATH" HOME="$T" bash "$HERE/cvs_guard.sh" 2>&1)
  rc=$?
  if [ "$rc" -eq "$expected" ]; then
    echo "  OK  $label"; PASS=$((PASS+1))
  else
    echo "  KO  $label (got $rc) :: ${out:0:140}"; FAIL=$((FAIL+1))
  fi
}

echo "writes refused"
case_ 2 'cvs commit -m test'
case_ 2 'cvs -n update && cvs update'
case_ 2 'cvs update -n'
case_ 2 'cvs -d /repo commit -m test'
case_ 2 'cvs -nq update && cvs update'
case_ 2 'cvs -nq commit -m test'
case_ 2 'cvs -q update'
case_ 2 'cvs ta REL_1'
case_ 2 $'cvs -d /repo \\\n  commit -m x a.php'

echo "indirect writes refused"
case_ 2 'bash -c "cvs commit -m x a.php"'
case_ 2 'env CVSROOT=/tmp/r cvs commit -m x a.php'
case_ 2 '(cvs commit -m x a.php)'
case_ 2 'cd x && cvs commit -m y a.php'
case_ 2 '/usr/bin/cvs commit -m x a.php'
# An escaped pipe becomes live again once evaluated: the guard cannot trust escapes
case_ 2 'eval echo a\|cvs commit x'
case_ 2 'bash -c "echo a\\\|cvs commit x"'

echo "lone-grep exemption does not cover a separator, a substitution or an open quote"
case_ 2 'grep -n "cvs tag" f; cvs commit -m x a.php'
case_ 2 'grep "$(cvs commit -m x)" f'
case_ 2 'grep "x ; cvs commit -m x a.php'

echo "reads allowed"
case_ 0 'cvs diff -u file.php'
case_ 0 'cvs -q -n update 2>/dev/null | grep "^? "'
case_ 0 'cvs -d /repo rlog -h app/index.php'
case_ 0 'cvs -nq update'
case_ 0 'cvs -qn update -dP'
case_ 0 'cvs -d /repo -nq update'
case_ 0 'grep -n "cvs tag\|cvs rtag" src/main.rs'
case_ 0 'cvs log a.php'

echo "Result: $PASS OK, $FAIL failure(s)"
[ "$FAIL" -eq 0 ]
