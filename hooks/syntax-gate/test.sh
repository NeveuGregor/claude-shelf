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
# Test bench for the syntax-gate brick: a broken and a valid file per language, forged
# PostToolUse payloads, clean environment. A language whose checker is not installed on
# this machine is reported as skipped, not as a failure.
#
# Usage: bash test.sh
# Exit code: 0 if everything passes, 1 otherwise.

set -u

HERE=$(cd "$(dirname "$0")" && pwd)
command -v jq >/dev/null 2>&1 || { echo "jq is required." >&2; exit 1; }

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/home" "$T/work" "$T/bin"
PASS=0; FAIL=0

ok() { echo "  OK  $1"; PASS=$((PASS+1)); }
ko() { echo "  KO  $1"; FAIL=$((FAIL+1)); }

# gate <label> <exit code> <file> [VAR=value ...]: clean environment, sets OUT. HOOK_PATH
# overrides PATH (to simulate a missing checker).
gate() {
  local label=$1 want=$2 file=$3 payload rc; shift 3
  payload=$(jq -cn --arg fp "$file" '{tool_name:"Edit",tool_input:{file_path:$fp}}')
  OUT=$(cd "$T/work" && printf '%s' "$payload" \
    | env -i PATH="${HOOK_PATH:-$PATH}" HOME="$T/home" "$@" bash "$HERE/syntax_gate.sh" 2>&1)
  rc=$?
  if [ "$rc" -eq "$want" ]; then ok "$label"; else ko "$label (wanted exit $want, got $rc) :: ${OUT:0:140}"; fi
}
# lang <tool> <extension> <broken content> <valid content> [message fragment]
lang() {
  local tool=$1 ext=$2 broken=$3 valid=$4 frag=${5:-}
  if ! command -v "$tool" >/dev/null 2>&1; then echo "  --  .$ext cases skipped: $tool is not installed"; return; fi
  printf '%s' "$broken" > "$T/work/broken.$ext"; printf '%s' "$valid" > "$T/work/valid.$ext"
  gate "blocks a broken .$ext file" 2 "$T/work/broken.$ext"
  if [ -n "$frag" ]; then
    grep -q "$frag" <<< "$OUT" && ok "message says: $frag" || ko "message lacks '$frag' :: ${OUT:0:140}"
  fi
  gate "accepts a valid .$ext file" 0 "$T/work/valid.$ext"
}

lang php php $'<?php\nclass Broken {\n' $'<?php\nclass Ok {}\n' 'Syntax error (php -l)'
lang node js $'function ( {\n' $'const a = 1;\n' 'node --check'
lang node mjs $'export const = ;\n' $'export const a = 1;\n'
lang node cjs $'module.exports = {;\n' $'module.exports = {};\n'
lang python3 py $'def (:\n' $'x = 1\n' 'Python syntax error'
lang bash sh $'if true; then\n' $'echo ok\n' 'bash -n'
lang bash bash $'echo "unclosed\n' $'echo ok\n'
lang jq json $'{ "a": }\n' $'{ "a": 1 }\n' 'Invalid JSON'
lang xmllint xml $'<a><b></a>\n' $'<a><b/></a>\n' 'Invalid XML'

echo "other cases"
printf '%s' $'this is not code {{{\n' > "$T/work/notes.txt"
gate "ignores an extension it does not cover (.txt)" 0 "$T/work/notes.txt"
printf '%s' $'<template><div></template>\n' > "$T/work/c.vue"
gate "ignores an extension it does not cover (.vue)" 0 "$T/work/c.vue"
gate "ignores a missing file" 0 "$T/work/missing.php"
OUT=$(printf '%s' '{"tool_name":"Edit","tool_input":{}}' | env -i PATH="$PATH" HOME="$T/home" bash "$HERE/syntax_gate.sh" 2>&1); RC=$?
[ "$RC" -eq 0 ] && ok "ignores a payload without file_path" || ko "payload without file_path exited $RC"

echo "scope: it runs everywhere unless a root is excluded"
mkdir -p "$T/work/vendored" "$T/work/vendored-other"
printf '%s' $'{ "a": }\n' > "$T/work/vendored/bad.json"
printf '%s' $'{ "a": }\n' > "$T/work/vendored-other/bad.json"
gate "blocks a broken file anywhere by default" 2 "$T/work/vendored/bad.json"
gate "SYNTAX_GATE_EXCLUDE_ROOTS skips a file under an excluded root" 0 "$T/work/vendored/bad.json" "SYNTAX_GATE_EXCLUDE_ROOTS=$T/work/vendored"
gate "an excluded root does not cover a sibling sharing its prefix" 2 "$T/work/vendored-other/bad.json" "SYNTAX_GATE_EXCLUDE_ROOTS=$T/work/vendored"
gate "every root of the exclusion list counts" 0 "$T/work/vendored/bad.json" "SYNTAX_GATE_EXCLUDE_ROOTS=$T/nowhere $T/work/vendored"
gate "an exclusion written with a trailing slash works" 0 "$T/work/vendored/bad.json" "SYNTAX_GATE_EXCLUDE_ROOTS=$T/work/vendored/"

echo "missing checker: skipped, no false alarm"
for t in jq bash; do ln -s "$(command -v "$t")" "$T/bin/$t"; done
printf '%s' $'<?php\nclass Broken {\n' > "$T/work/nophp.php"
printf '%s' $'function ( {\n' > "$T/work/nonode.js"
printf '%s' $'def (:\n' > "$T/work/nopy.py"
printf '%s' $'<a><b></a>\n' > "$T/work/noxml.xml"
for f in nophp.php nonode.js nopy.py noxml.xml; do
  HOOK_PATH="$T/bin" gate "skips .${f##*.} when its checker is not on PATH" 0 "$T/work/$f"
done

echo "Result: $PASS OK, $FAIL failure(s)"
[ "$FAIL" -eq 0 ]
