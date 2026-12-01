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
# Liveness test for git_guard.sh, on a throwaway tree: a fake CVS checkout (CVS/Root at
# its root and in a subdirectory, plus a new directory not yet added), a sibling whose
# name shares the prefix, a plain directory and an "export" without CVS metadata.
#
# Usage: bash test.sh
# Exit code: 0 if everything passes, 1 otherwise.

set -u

HERE=$(cd "$(dirname "$0")" && pwd)
command -v jq >/dev/null 2>&1 || { echo "jq is required." >&2; exit 1; }

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
PASS=0; FAIL=0

CO="$T/co"; SP="$T/my co"
mkdir -p "$CO/CVS" "$CO/sub/CVS" "$CO/new" "$T/cox" "$T/plain" "$T/export/a" "$T/export-x" "$SP/CVS"
for d in "$CO" "$CO/sub" "$SP"; do echo ":pserver:anon@cvs.example.org:/cvsroot" > "$d/CVS/Root"; done

# case_ <label> <expected exit> <cwd> <command> [VAR=value ...]
case_() {
  local label=$1 expected=$2 cwd=$3 cmd=$4 out rc
  shift 4
  out=$(jq -cn --arg d "$cwd" --arg c "$cmd" '{cwd:$d,tool_name:"Bash",tool_input:{command:$c}}' \
    | env -i PATH="$PATH" HOME="$T" "$@" bash "$HERE/git_guard.sh" 2>&1)
  rc=$?
  if [ "$rc" -eq "$expected" ]; then
    echo "  OK  $label"; PASS=$((PASS+1))
  else
    echo "  KO  $label (expected exit $expected, got $rc) :: ${out:0:160}"; FAIL=$((FAIL+1))
  fi
}

echo "refused inside a CVS checkout"
case_ "git commit in a checkout subdirectory" 2 "$CO/sub" "git commit -m test"
case_ "git push in a checkout subdirectory" 2 "$CO/sub" "git push origin main"
case_ "git commit at the checkout root" 2 "$CO" "git commit -m test"
case_ "git commit in a directory not yet added to CVS" 2 "$CO/new" "git commit -m test"
case_ "git -C <checkout> commit run from elsewhere" 2 "$T/plain" "git -C $CO commit -m test"
case_ "cd <checkout> && git pull run from elsewhere" 2 "$T/plain" "cd $CO && git pull"
case_ "relative git -C ../co resolved against the session directory" 2 "$T/plain" "git -C ../co commit -m test"
case_ "cd ~/co && git pull (tilde expanded)" 2 "$T/plain" "cd ~/co && git pull"
case_ "--work-tree=<checkout>" 2 "$T/plain" "git --work-tree=$CO commit -m test"
case_ "quoted checkout path with a space" 2 "$T/plain" "cd \"$SP\" && git pull"
case_ "git rebase in a checkout" 2 "$CO" "git rebase main"
case_ "git cherry-pick in a checkout" 2 "$CO" "git cherry-pick abc123"
case_ "git commit-tree (plumbing that writes a commit) in a checkout" 2 "$CO" "git commit-tree abc -m x"

echo "refused under GIT_GUARD_EXTRA_ROOTS"
case_ "session under an extra root without CVS metadata" 2 "$T/export/a" "git commit -m test" "GIT_GUARD_EXTRA_ROOTS=$T/export"
case_ "command naming an extra root" 2 "$T/plain" "git -C $T/export commit -m x" "GIT_GUARD_EXTRA_ROOTS=$T/export/"

echo "allowed"
case_ "git commit outside any checkout" 0 "$T/plain" "git commit -m test"
case_ "git status inside a checkout" 0 "$CO/sub" "git status"
case_ "git log and git diff inside a checkout" 0 "$CO" "git log -3 && git diff HEAD"
case_ "git merge-base (a read) inside a checkout" 0 "$CO" "git merge-base main topic"
case_ "sibling directory sharing the prefix (cox)" 0 "$T/cox" "git commit -m test"
case_ "prefix sibling of an extra root (export-x)" 0 "$T/export-x" "git commit -m test" "GIT_GUARD_EXTRA_ROOTS=$T/export"

echo "Result: $PASS OK, $FAIL failure(s)"
[ "$FAIL" -eq 0 ]
