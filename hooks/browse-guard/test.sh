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
# Liveness test for browse_guard.sh: remote targets it must refuse, through MCP browser
# tools and through Bash, including URLs disguised the way a browser still reads them;
# local targets and non-browser commands it must let through. Nothing is fetched: the
# hook only reads the payload.
#
# Usage: bash test.sh
# Exit code: 0 if everything passes, 1 otherwise.

set -u

HERE=$(cd "$(dirname "$0")" && pwd)
command -v jq >/dev/null 2>&1 || { echo "jq is required." >&2; exit 1; }

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
PASS=0; FAIL=0

# check <label> <expected exit> <payload JSON> [VAR=value ...]
check() {
  local label=$1 expected=$2 payload=$3 out rc
  shift 3
  out=$(printf '%s' "$payload" | env -i PATH="$PATH" HOME="$T" "$@" bash "$HERE/browse_guard.sh" 2>&1)
  rc=$?
  if [ "$rc" -eq "$expected" ]; then
    echo "  OK  $label"; PASS=$((PASS+1))
  else
    echo "  KO  $label (expected exit $expected, got $rc) :: ${out:0:160}"; FAIL=$((FAIL+1))
  fi
}

echo "MCP browser tools"
check "local navigation allowed" 0 \
  '{"tool_name":"mcp__playwright__browser_navigate","tool_input":{"url":"http://localhost/app/"}}'
check "remote instance REFUSED" 2 \
  '{"tool_name":"mcp__playwright__browser_navigate","tool_input":{"url":"https://catalog.customer.example.com/app/"}}'
check "nested remote URL seen" 2 \
  '{"tool_name":"mcp__playwright__browser_tabs","tool_input":{"urls":["http://localhost/ok","https://customer.example.com/app/"]}}'
check "action without a URL ignored" 0 \
  '{"tool_name":"mcp__playwright__browser_click","tool_input":{"element":"button","ref":"e1"}}'
# Tool names taken from @playwright/mcp (tools/list), not guessed. These two can navigate
# by running code, without a `url` parameter: the guard inspects EVERY string of
# tool_input, not one named field.
check "URL inside JS code seen" 2 \
  '{"tool_name":"mcp__playwright__browser_evaluate","tool_input":{"function":"() => { location.href = \"https://customer.example.com/app/\" }"}}'
check "run_code_unsafe covered" 2 \
  '{"tool_name":"mcp__playwright__browser_run_code_unsafe","tool_input":{"code":"await page.goto(\"https://customer.example.com/app/\")"}}'
check "JS code without a URL allowed" 0 \
  '{"tool_name":"mcp__playwright__browser_evaluate","tool_input":{"function":"() => document.title"}}'

echo "host parsing: the host is the one the browser will use"
check "[::1] allowed" 0 \
  '{"tool_name":"mcp__playwright__browser_navigate","tool_input":{"url":"http://[::1]:8080/app/"}}'
check "host read after the credentials" 2 \
  '{"tool_name":"mcp__playwright__browser_navigate","tool_input":{"url":"http://localhost:x@customer.example.com/app/"}}'
check "backslash in the host refused" 2 \
  '{"tool_name":"mcp__playwright__browser_navigate","tool_input":{"url":"http://customer.example.com\\@localhost/app/"}}'
check "extra slashes skipped" 2 \
  '{"tool_name":"mcp__playwright__browser_navigate","tool_input":{"url":"http:///customer.example.com/app/"}}'
check "@ escaped in JS refused" 2 \
  '{"tool_name":"mcp__playwright__browser_evaluate","tool_input":{"function":"() => { location.href = \"http://localhost\\x3ax\\x40customer.example.com/app/\" }"}}'
check "URL split by a newline glued back" 2 \
  '{"tool_name":"mcp__playwright__browser_navigate","tool_input":{"url":"http://localhost\n:x@customer.example.com/app/"}}'
check "URL without // seen" 2 \
  '{"tool_name":"mcp__playwright__browser_navigate","tool_input":{"url":"http:customer.example.com/app/"}}'

echo "other MCP servers"
# chrome-devtools-mcp: a dashed name, that a *chrome_devtools* pattern did not see.
check "chrome-devtools local navigation allowed" 0 \
  '{"tool_name":"mcp__chrome-devtools__navigate_page","tool_input":{"type":"url","url":"http://localhost/app/"}}'
check "chrome-devtools remote instance REFUSED" 2 \
  '{"tool_name":"mcp__chrome-devtools__navigate_page","tool_input":{"type":"url","url":"https://customer.example.com/app/"}}'
check "capitalised Browser tool name REFUSED on a remote host" 2 \
  '{"tool_name":"mcp__Claude_Browser__navigate","tool_input":{"url":"https://customer.example.com/app/"}}'

echo "Bash"
check "npm install not hindered" 0 \
  '{"tool_name":"Bash","tool_input":{"command":"npm i playwright-core --registry https://registry.npmjs.org"}}'
check "curl left alone" 0 \
  '{"tool_name":"Bash","tool_input":{"command":"curl -s https://api.example.com/ping"}}'
check "URL split by a newline in Bash glued back" 2 \
  '{"tool_name":"Bash","tool_input":{"command":"node drive-playwright.js http://localhost\n:x@customer.example.com/app/"}}'
# The npm exclusion only covers the install segment, not the whole command.
check "navigation chained after npm install REFUSED" 2 \
  '{"tool_name":"Bash","tool_input":{"command":"npm i playwright-core && node drive.js https://customer.example.com/app/"}}'
check "npm install chained to a local navigation allowed" 0 \
  '{"tool_name":"Bash","tool_input":{"command":"(cd e2e && npm i playwright-core --registry https://registry.npmjs.org); node drive.js http://localhost/app/"}}'
check "web-browse harness to a remote host REFUSED" 2 \
  '{"tool_name":"Bash","tool_input":{"command":"node ~/.claude/skills/web-browse/session.cjs open https://customer.example.com/"}}'
check "cd into the web-browse harness, then drive it to a remote host REFUSED" 2 \
  '{"tool_name":"Bash","tool_input":{"command":"cd ~/.claude/skills/web-browse && node session.cjs open https://customer.example.com/"}}'
check "selenium driver to a remote host REFUSED" 2 \
  '{"tool_name":"Bash","tool_input":{"command":"python3 selenium_run.py https://customer.example.com/"}}'

echo "allow-list"
check "host added to BROWSE_GUARD_ALLOWED_HOSTS allowed" 0 \
  '{"tool_name":"mcp__playwright__browser_navigate","tool_input":{"url":"http://dev.internal:8080/app/"}}' \
  "BROWSE_GUARD_ALLOWED_HOSTS=localhost dev.internal"
check "a narrowed list drops localhost" 2 \
  '{"tool_name":"mcp__playwright__browser_navigate","tool_input":{"url":"http://localhost/app/"}}' \
  "BROWSE_GUARD_ALLOWED_HOSTS=127.0.0.1"

echo "Result: $PASS OK, $FAIL failure(s)"
[ "$FAIL" -eq 0 ]
