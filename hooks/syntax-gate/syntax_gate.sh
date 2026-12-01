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
# PostToolUse (Edit/Write/MultiEdit): blocking syntax check of the file just written, by
# extension: php (php -l), js / mjs / cjs (node --check), py (ast.parse), sh / bash
# (bash -n), json (jq), xml (xmllint). It replaces a "check the syntax before concluding"
# instruction in CLAUDE.md: the cost becomes constant and out of the model's control.
# A checker that is not installed is skipped silently (no false alarm). Files under
# SYNTAX_GATE_EXCLUDE_ROOTS are skipped, for instance a tree already covered by a heavier
# quality gate, so that it is not linted twice. Other extensions (ts, vue, rs...) are not
# covered on purpose: no reliable checker without the project's own configuration, and
# a linter without a local ruleset produces noise, not a verdict.

set -f   # the roots list holds paths: never expand it against the disk
SYNTAX_GATE_EXCLUDE_ROOTS="${SYNTAX_GATE_EXCLUDE_ROOTS:-}"

INPUT=$(cat)
FILE=$(jq -r '.tool_input.file_path // empty' <<< "$INPUT")
[ -n "$FILE" ] || exit 0

for ROOT in $SYNTAX_GATE_EXCLUDE_ROOTS; do
  case "$FILE" in "${ROOT%/}"/*) exit 0 ;; esac
done

[ -f "$FILE" ] || exit 0

fail() {
  echo "$1" >&2
  echo "$2" >&2
  exit 2
}

case "${FILE##*.}" in
  php)
    command -v php >/dev/null 2>&1 || exit 0
    OUT=$(php -l "$FILE" 2>&1) || fail "Syntax error (php -l):" "$OUT"
    ;;
  js|mjs|cjs)
    command -v node >/dev/null 2>&1 || exit 0
    OUT=$(node --check "$FILE" 2>&1) || fail "Syntax error (node --check):" "$OUT"
    ;;
  py)
    command -v python3 >/dev/null 2>&1 || exit 0
    # ast.parse rather than py_compile: no __pycache__ written next to the file.
    # SyntaxError caught to report one useful line, not a traceback.
    OUT=$(python3 - "$FILE" <<'PY' 2>&1
import ast, sys
path = sys.argv[1]
try:
    ast.parse(open(path, encoding="utf-8").read(), path)
except SyntaxError as e:
    sys.exit(f"{path}:{e.lineno}:{e.offset}: {e.msg}")
PY
    ) || fail "Python syntax error:" "$OUT"
    ;;
  sh|bash)
    OUT=$(bash -n "$FILE" 2>&1) || fail "Syntax error (bash -n):" "$OUT"
    ;;
  json)
    OUT=$(jq empty "$FILE" 2>&1) || fail "Invalid JSON:" "$OUT"
    ;;
  xml)
    command -v xmllint >/dev/null 2>&1 || exit 0
    OUT=$(xmllint --noout "$FILE" 2>&1) || fail "Invalid XML (xmllint --noout):" "$OUT"
    ;;
esac

exit 0
