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
# PreToolUse Bash: refuses every CVS command that writes.
# Reads stay allowed: status, diff, log, rlog, annotate, history, and the dry run
# `cvs -n update`. Writes (commit, update included) are run by the user, outside Claude.

INPUT=$(cat)
CMD=$(jq -r '.tool_input.command // empty' <<< "$INPUT")
# A line continued with "\" is a single command: `cvs -d /repo \⏎ commit`
CMD=${CMD//$'\\\n'/ }

# A lone grep runs nothing: its pattern may quote `cvs tag\|cvs rtag` safely.
# Exempted only on a single line, without $( or backquote, even inside quotes, and
# only if nothing is left outside quotes: no separator, redirection, parenthesis or
# unmatched quote. No wider exemption: `eval echo a\|cvs commit` does run the commit,
# an escape proves nothing as soon as the text is evaluated again.
if [[ $CMD != *$'\n'* && $CMD != *'$('* && $CMD != *'`'* ]] \
  && grep -qE '^[[:space:]]*(grep|egrep|fgrep)[[:space:]]' <<< "$CMD"; then
  NU=$(sed -E "s/\\\\.|'[^']*'|\"([^\"\\\\]|\\\\.)*\"//g" <<< "$CMD")
  grep -q "[\"';&|()<>]" <<< "$NU" || exit 0
fi

# Global option: flags (-q, -nq), option with an attached argument (-d/repo, -z9)
# or a separate one (-d /repo, -qd "/my repo") — -d -e -s -T -z -b take an argument,
# otherwise `cvs -d /repo commit` would slip through
ARG="(\"[^\"]*\"|'[^']*'|[^[:space:]]+)"
OPT="[[:space:]]+(-[^bdesTz[:space:]]+|-[^bdesTz[:space:]]*[bdesTz][^[:space:]]+|-[^bdesTz[:space:]]*[bdesTz][[:space:]]+$ARG)"

# `cvs -n update` is a dry run (global option -n: no file touched), including when
# grouped with other flags (-nq, -qn): neutralised before the check, one occurrence
# at a time, so that `cvs -n update && cvs update` stays blocked on the second command
DRY="-[^bdesTz[:space:]]*n[^bdesTz[:space:]]*"
CHECK=$(sed -E "s/(cvs($OPT)*[[:space:]]+$DRY($OPT)*[[:space:]]+)(update|upd|up)\b/\1dry-run/g" <<< "$CMD")

# cvs anywhere, as a word (/usr/bin/cvs, \cvs, "cvs" included), followed by global
# options then a write subcommand or one of its synonyms (cvs --help-synonyms). No
# anchoring at the start of a segment: no list of prefixes would ever be complete
# (env, sudo, xargs, timeout, bash -c, eval, ssh, find -exec…). The price: a mention
# inside an argument (echo, commit message) is refused too.
SUB="commit|ci|com|add|ad|new|remove|rm|delete|tag|ta|freeze|rtag|rt|rfreeze|import|im|imp|export|exp|ex|release|re|rel|update|up|upd|checkout|co|get|admin|adm|rcs|watch|edit|unedit"
if grep -qE "(^|[^[:alnum:]_.-])cvs[\"']?($OPT)*[[:space:]]+($SUB)([^[:alnum:]_.:/-]|$)" <<< "$CHECK"; then
  printf '%s\n' "CVS write command refused — the user runs those, outside Claude. Allowed reads: cvs status, diff, log, rlog, annotate, history, -n update, -nq update. A mere mention is enough to refuse (heredoc, commit message): to search for or write such text, use Grep, Edit or Write, or a lone grep." >&2
  exit 2
fi

exit 0
