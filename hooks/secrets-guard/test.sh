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
# Liveness test for secrets_guard.sh: one payload per protected family (vault, private
# key, credential file, configured extra name, dotenv), through Read, Grep and Bash,
# plus the look-alikes that must pass (templates, public keys, .envrc, process.env).
# HOME points at a throwaway directory, so the default vault is $T/.claude-secrets.
#
# Usage: bash test.sh
# Exit code: 0 if everything passes, 1 otherwise.

set -u

HERE=$(cd "$(dirname "$0")" && pwd)
command -v jq >/dev/null 2>&1 || { echo "jq is required." >&2; exit 1; }

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
PASS=0; FAIL=0

# check <label> <expected exit> <tool_input JSON> [VAR=value ...]
check() {
  local label=$1 expected=$2 input=$3 out rc
  shift 3
  out=$(jq -cn --argjson i "$input" '{tool_input:$i}' \
    | env -i PATH="$PATH" HOME="$T" "$@" bash "$HERE/secrets_guard.sh" 2>&1)
  rc=$?
  if [ "$rc" -eq "$expected" ]; then
    echo "  OK  $label"; PASS=$((PASS+1))
  else
    echo "  KO  $label (expected exit $expected, got $rc) :: ${out:0:160}"; FAIL=$((FAIL+1))
  fi
}
cmd()  { jq -cn --arg c "$1" '{command:$c}'; }
file() { jq -cn --arg f "$1" '{file_path:$f}'; }

echo "secrets vault"
check "Bash cat of the canary store in the default vault" 2 "$(cmd 'cat ~/.claude-secrets/canary/x')"
check "Read of the mysql option file in the default vault" 2 "$(file "$T/.claude-secrets/mysql-readonly.cnf")"
check "Read of the vault name under another prefix" 2 "$(file '/srv/u/.claude-secrets/canary/x')"
check "Bash via \$HOME" 2 "$(cmd 'cat $HOME/.claude-secrets/x')"
check "Bash relative path after a cd" 2 "$(cmd 'cd ~ && cat .claude-secrets/x')"
check "custom CLAUDE_SECRETS_DIR, full path" 2 "$(cmd "cat $T/vault/x")" "CLAUDE_SECRETS_DIR=$T/vault"
check "custom CLAUDE_SECRETS_DIR, Grep path" 2 '{"pattern":"pass","path":"/somewhere/vault"}' "CLAUDE_SECRETS_DIR=$T/vault"
check "vault name followed by a glob" 2 "$(cmd 'cat ~/.claude-secrets*/canary/x')"

echo "private keys and credential files"
check "Read of an SSH private key" 2 "$(file '/home/u/.ssh/id_rsa')"
check "Bash cat of an ed25519 key" 2 "$(cmd 'cat ~/.ssh/id_ed25519')"
check "Bash cat of the AWS credentials" 2 "$(cmd 'cat ~/.aws/credentials')"
check "glob entry: a PKCS#12 bundle" 2 "$(cmd 'openssl pkcs12 -in cert.p12 -nokeys')"
check "Grep through its glob field" 2 '{"pattern":"password","glob":"**/.git-credentials"}'
check "quoted path" 2 "$(cmd "grep pass '/home/u/.pgpass'")"
check "option value after =" 2 "$(cmd 'mysql --defaults-extra-file=~/.my.cnf -e x')"
check "local env file of a tool, in Bash" 2 "$(cmd 'cd ~/.claude/web-browse && cat env.local')"
check "protected name followed by a glob" 2 "$(cmd 'cat ~/.claude/x/env.local*')"
check "private key name followed by a glob" 2 "$(cmd 'cat ~/.ssh/id_rsa*')"
check "configured extra name, Read" 2 "$(file '/srv/site/wp-config.php')" "SECRETS_GUARD_EXTRA_FILES=wp-config.php"
check "configured extra name, Bash" 2 "$(cmd 'grep DB_PASSWORD wp-config.php')" "SECRETS_GUARD_EXTRA_FILES=wp-config.php"

echo "dotenv files"
check "Bash cat of the dotenv file" 2 "$(cmd 'cat .env')"
check "Read of a dotenv variant" 2 "$(file '/srv/project/.env.local')"
check "dotenv template blocked too" 2 "$(cmd 'cat .env.example')"
check "Notebook path field" 2 '{"notebook_path":"/srv/project/.env"}'

echo "allowed"
check "public SSH key" 0 "$(cmd 'cat ~/.ssh/id_rsa.pub')"
check "template of a protected name" 0 "$(file '/srv/u/.claude/web-browse/env.local.example')"
check ".envrc and process.env" 0 "$(cmd 'cat .envrc; node -e "console.log(process.env.HOME)"')"
check "extra name not configured" 0 "$(file '/srv/site/wp-config.php')"
check "ordinary file" 0 "$(file '/srv/app/index.php')"
check "Grep pattern naming a key is not a path" 0 '{"pattern":"id_rsa","path":"/srv/app"}'

echo "Result: $PASS OK, $FAIL failure(s)"
[ "$FAIL" -eq 0 ]
