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
# canary_compact.sh — PostCompact: a compaction is the moment the context gets lost,
# so the canary asks its question at the next Stop instead of waiting for CANARY_EVERY
# turns. We arm the counter (count = CANARY_EVERY - 1) and lift the postponement
# (postponed = 3, see canary_stop.sh). Only the idle phase is touched.
# Nothing on stdout: this hook must not inject anything into the context.
#
# Variables (same defaults as canary_stop.sh; override them in the "env" block of settings.json):
#   CANARY_SECRETS_DIR  default $HOME/.claude-secrets/canary
#   CANARY_EVERY        default 15

CANARY_SECRETS_DIR="${CANARY_SECRETS_DIR:-$HOME/.claude-secrets/canary}"
CANARY_EVERY="${CANARY_EVERY:-15}"

INPUT=$(cat)
SID=$(jq -r '.session_id // empty' <<< "$INPUT" 2>/dev/null)
case "$SID" in ''|*[!A-Za-z0-9-]*) exit 0 ;; esac

STATE="$CANARY_SECRETS_DIR/$SID"
[ -f "$STATE" ] || exit 0
[ "$(jq -r '.phase' "$STATE" 2>/dev/null)" = idle ] || exit 0

umask 077
TMP=$(mktemp "$CANARY_SECRETS_DIR/.compact.XXXXXX") || exit 0
if jq --argjson n "$((CANARY_EVERY - 1))" '.count = $n | .postponed = 3' "$STATE" > "$TMP" 2>/dev/null; then
  mv -f "$TMP" "$STATE"
else
  rm -f "$TMP"
fi
exit 0
