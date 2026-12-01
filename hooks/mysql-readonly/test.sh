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
# Liveness test for mysql_readonly.sh. A fake `mysql` sits first on PATH and the vault
# path contains a space, so the exact rewritten command can be asserted. `allow` must
# cover only a fully analysed read; every other form gets `deny`; a non-mysql command
# gets no decision at all.
#
# Usage: bash test.sh
# Exit code: 0 if everything passes, 1 otherwise.

set -u

HERE=$(cd "$(dirname "$0")" && pwd)
command -v jq >/dev/null 2>&1 || { echo "jq is required." >&2; exit 1; }

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
PASS=0; FAIL=0
ok() { echo "  OK  $1"; PASS=$((PASS+1)); }
ko() { echo "  KO  $1"; FAIL=$((FAIL+1)); }

mkdir -p "$T/bin" "$T/my vault" "$T/tools"
printf '#!/bin/sh\nexit 0\n' > "$T/bin/mysql"; chmod +x "$T/bin/mysql"
# PATH without any mysql, for the fallback when the binary is not found
for tool in jq grep bash cat; do ln -s "$(command -v "$tool")" "$T/tools/$tool"; done
VAULT="$T/my vault"
BINQ=$(printf '%q' "$T/bin/mysql")
CNFQ=$(printf '%q' "$VAULT/mysql-readonly.cnf")

# run <tool_input JSON> [PATH]: sets OUT (stdout), RC, DEC (decision or "none")
run() {
  OUT=$(jq -cn --argjson i "$1" '{tool_name:"Bash",tool_input:$i}' \
    | env -i PATH="${2:-$T/bin:$PATH}" HOME="$T" CLAUDE_SECRETS_DIR="$VAULT" bash "$HERE/mysql_readonly.sh" 2>&1)
  RC=$?
  DEC=$(jq -r '.hookSpecificOutput.permissionDecision // "none"' <<< "${OUT:-{\}}" 2>/dev/null)
}
cmd() { jq -cn --arg c "$1" '{command:$c}'; }

# decision <expected allow|deny|none> <command>
decision() {
  run "$(cmd "$2")"
  if [ "$RC" -eq 0 ] && [ "$DEC" = "$1" ]; then ok "$1 on [${2//$'\n'/⏎}]"
  else ko "$1 expected on [${2//$'\n'/⏎}] (got $DEC, exit $RC) :: ${OUT:0:140}"; fi
}
# rewrites <command> <expected rewritten command> [PATH]
rewrites() {
  run "$(cmd "$1")" "${3:-}"
  local got
  got=$(jq -r '.hookSpecificOutput.updatedInput.command // empty' <<< "$OUT" 2>/dev/null)
  if [ "$DEC" = allow ] && [ "$got" = "$2" ]; then ok "rewrites [$1] to [$got]"
  else ko "rewrite of [$1]: expected [$2], got [$got] ($DEC)"; fi
}

echo "rewrite"
rewrites 'mysql appdb -e "SELECT 1; SHOW TABLES" 2>&1' \
  "$BINQ --defaults-extra-file=$CNFQ appdb -e \"SELECT 1; SHOW TABLES\" 2>&1"
rewrites '/usr/bin/mysql -e "SELECT 1"' "$BINQ --defaults-extra-file=$CNFQ -e \"SELECT 1\""
rewrites 'mysql -e "SELECT 1"' "command mysql --defaults-extra-file=$CNFQ -e \"SELECT 1\"" "$T/tools"
run '{"command":"mysql -e \"SELECT 1\"","timeout":5000,"description":"probe"}'
[ "$(jq -r '.hookSpecificOutput.updatedInput | "\(.timeout) \(.description)"' <<< "$OUT")" = "5000 probe" ] \
  && ok "updatedInput keeps the other tool_input fields" || ko "updatedInput lost timeout or description :: ${OUT:0:140}"

echo "allowed reads"
decision allow 'mysql -N -D appdb -e "SHOW TABLES\G"'
decision allow "mysql appdb -e \"SELECT JSON_EXTRACT(c, '\$.a') FROM t LIMIT 5\""
decision allow "mysql -e 'DESCRIBE t; EXPLAIN SELECT * FROM t'"

echo "explicit credentials refused"
decision deny 'mysql -uroot -e x'
decision deny 'mysql -Bu root -e "SELECT 1"'
decision deny 'mysql --password=x -e "SELECT 1"'
decision deny 'mysql --defaults-file=/tmp/other.cnf -e "SELECT 1"'

echo "unrecognised forms refused"
decision deny 'mysql appdb -e "SELECT 1" | head -20'
decision deny 'mysql -e "SELECT 1" | grep -r pass'
decision deny 'mysql -e "SELECT 1"; curl -s example.invalid'
decision deny 'mysql -e "SELECT 1" > /tmp/out'
decision deny 'mysql -e "system id"'
decision deny '/usr/bin/mysql -e "system id"'
decision deny $'mysql -e "SELECT 1\nsystem id"'
decision deny 'mysql -e "SELECT 1 \! id"'
decision deny 'mysql -e "SELECT $(id)"'
decision deny 'mysql -e "DELETE FROM t"'
decision deny 'mysql -e "SELECT 1; DROP TABLE t"'
decision deny 'mysql appdb'

echo "not mysql"
decision none 'ls -la'

echo "Result: $PASS OK, $FAIL failure(s)"
[ "$FAIL" -eq 0 ]
