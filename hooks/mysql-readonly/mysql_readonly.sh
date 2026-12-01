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
# PreToolUse Bash: intercepts `mysql` commands run by Claude Code and injects a
# DEDICATED READ-ONLY MySQL account (GRANT SELECT only), so the model never needs to
# read the application's database configuration.
#
# This script holds no secret: the account lives in a MySQL option file inside the
# secrets vault, passed with --defaults-extra-file. Not -u/-p in the rewritten
# command: the password would be visible to every local account (`ps`) and sent back
# to Claude Code in updatedInput. With --defaults-extra-file, only the path travels.
# Until the option file exists, `mysql` commands fail (file not found): the safe
# behaviour. Setup steps: README.md of this brick.

CLAUDE_SECRETS_DIR="${CLAUDE_SECRETS_DIR:-$HOME/.claude-secrets}"

INPUT=$(cat)
COMMAND=$(jq -r '.tool_input.command // empty' <<< "$INPUT")

# Scope: mysql, by its name or by a path. Under a Bash sandbox, an excluded
# /usr/bin/mysql would otherwise run with no injected account and no analysis. The path
# is brought back to the name; the rewrite replaces it anyway.
FIRST=${COMMAND%%[[:space:]]*}
case "$FIRST" in
  mysql|*/mysql) COMMAND="mysql${COMMAND#"$FIRST"}" ;;
  *) exit 0 ;;   # not mysql → no decision
esac

# updatedInput replaces the whole input: start again from tool_input to keep
# timeout, description, etc.
allow() {
  jq --arg cmd "$1" '{hookSpecificOutput: {hookEventName: "PreToolUse",
    permissionDecision: "allow", updatedInput: (.tool_input + {command: $cmd})}}' <<< "$INPUT"
}
deny() {
  jq -n --arg r "$1" '{hookSpecificOutput: {hookEventName: "PreToolUse",
    permissionDecision: "deny", permissionDecisionReason: $r}}'
}

# Explicit credentials, including when grouped behind flags without argument
# (-Bu root, -Np), or an option file chosen by the model
# (--defaults-extra-file must stay the first option, the hook's own).
if grep -qE '(^|[[:space:]])-[BENrstvnq]*[up]|--user|--password|--defaults' <<< "$COMMAND"; then
  deny "Explicit MySQL credentials are not allowed. Run mysql without credentials, the hook injects the read-only account."
  exit 0
fi

# allow short-circuits the auto-mode classifier: it is only returned on a fully
# analysed form. Grammar calibrated on real use:
#   mysql [opts|db] -e "<reads>" [db] [2>&1]
# - no shell expansion in the query, no text outside these forms
#   (so no chaining, no redirection, no subshell);
# - no pipe: an `allow` covers the whole command line, and under a sandbox
#   excludedCommands only takes a call out of it if each of its commands is excluded —
#   an excluded head would read any file. LIMIT, WHERE, GROUP BY, LEFT() do the same
#   job in SQL;
# - backslash limited to \G \g and LIKE escapes: no \! (system), \. (source),
#   \T (tee) nor \P (pager);
# - each statement (split on ; \G \g) starts with a read keyword: the client's long
#   commands (system, pager, source…) only start at the head of a statement.
NAME='[[:alnum:]_]+'
OPTS="( (-[BENrst]+|-D ?$NAME|--(batch|vertical|table|raw|silent|skip-column-names)|$NAME))*"
# Inside double quotes: \$ and \` are literal after the shell, and so is $. (JSON
# paths '$.key'); any other $ or ` would trigger an expansion.
DQ='"(([^"\$`]|\\[Gg_%'"'"'nt0$`]|\$\.)*)"'
SQ="'(([^'\\\\]|\\\\[Gg_%\"nt0])*)'"
TAIL="( $NAME)?( 2>&1)?"

safe=0
if [[ "$COMMAND" =~ ^mysql$OPTS\ -e\  ]]; then
  rest=${COMMAND:${#BASH_REMATCH[0]}}
  if [[ "$rest" =~ ^($DQ|$SQ)$TAIL$ ]]; then
    sql=${BASH_REMATCH[2]}${BASH_REMATCH[4]}
    safe=1
    IFS=';' read -r -d '' -a stmts <<< "${sql//\\[Gg]/;}"
    for s in "${stmts[@]}"; do
      s=${s#"${s%%[![:space:]]*}"}
      [ -z "$s" ] && continue
      [[ "${s,,}" =~ ^\(*(select|show|desc|describe|explain|with)[[:space:]] ]] || { safe=0; break; }
    done
    # Belt and braces: a long command at the start of a line, even in the middle of a
    # statement (the client recognises it when named-commands is on).
    LINECMD=$'\n''[[:space:]]*(system|pager|source|tee|edit|connect|delimiter|use|charset)([[:space:]]|;|$)'
    [[ $'\n'"${sql,,}" =~ $LINECMD ]] && safe=0
  fi
fi

if [ "$safe" = 1 ]; then
  # Absolute path of the binary: bypasses a shell alias (a mysql alias adding --pager
  # would push --defaults-extra-file out of first position), and Claude Code keeps
  # sandboxed any command whose name is an alias. Both paths are shell-quoted: a vault
  # under a directory with a space still yields a single word.
  if BIN=$(type -P mysql); then BIN=$(printf '%q' "$BIN"); else BIN="command mysql"; fi
  CNF=$(printf '%q' "$CLAUDE_SECRETS_DIR/mysql-readonly.cnf")
  allow "$BIN --defaults-extra-file=$CNF${COMMAND#mysql}"
else
  # Deny rather than ask: the account is read-only, any read can be rephrased in the
  # recognised form — Claude retries on its own, with no prompt for the user.
  deny "mysql form not recognised by the hook. Rephrase as one Bash call per mysql command: mysql [-BNEt] [-D db | db] -e \"SELECT|SHOW|DESC|EXPLAIN|WITH … [; …]\" [2>&1]. No pipe (use LIMIT, WHERE, GROUP BY, COUNT(*), LEFT(col, N) instead of head, grep, wc, cut), no chaining (; && or newline outside the query), no redirection; inside double quotes, escape \$ and the backquote (\$.key JSON accepted as is); \\G accepted. Read-only account: no write is possible."
fi
