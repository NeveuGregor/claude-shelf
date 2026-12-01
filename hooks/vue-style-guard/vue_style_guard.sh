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
# PreToolUse (Edit/Write/MultiEdit): forbids any CSS in the .vue components under
# VUE_STYLE_GUARD_ROOTS (team rule: no CSS in Vue components). Denies a <style> block
# and any style / :style / v-bind:style attribute introduced by the edit.
# Adapted from the vue_no_style.sh hook by Quentin (@dev-quentin). Two differences: scope bounded to
# VUE_STYLE_GUARD_ROOTS, and the check bears on the content the edit REALLY introduces
# (new_string for Edit / MultiEdit), not on what is already on disk before the edit: the
# original re-read the file as is for Edit, so it only saw a <style> added by the edit if
# the file already contained one.

set -f   # the roots list holds paths: never expand it against the disk
VUE_STYLE_GUARD_ROOTS="${VUE_STYLE_GUARD_ROOTS:-${CLAUDE_PROJECT_DIR:-$PWD}}"

INPUT=$(cat)
TOOL=$(jq -r '.tool_name // empty' <<< "$INPUT")
FILE=$(jq -r '.tool_input.file_path // empty' <<< "$INPUT")

IN_SCOPE=0
for ROOT in $VUE_STYLE_GUARD_ROOTS; do
  case "$FILE" in "${ROOT%/}"/*) IN_SCOPE=1 ;; esac
done
[ "$IN_SCOPE" = 1 ] || exit 0
[[ "$FILE" == *.vue ]] || exit 0

case "$TOOL" in
  Write)
    CONTENT=$(jq -r '.tool_input.content // empty' <<< "$INPUT")
    ;;
  Edit)
    CONTENT=$(jq -r '.tool_input.new_string // empty' <<< "$INPUT")
    ;;
  MultiEdit)
    CONTENT=$(jq -r '[.tool_input.edits[]?.new_string // empty] | join("\n")' <<< "$INPUT")
    ;;
  *)
    exit 0
    ;;
esac

STYLE_BLOCK=$(grep -n -i -E '<style(\s|>)' <<< "$CONTENT")
INLINE_STYLE=$(grep -n -E '(^|[^a-zA-Z0-9_:-])(:|v-bind:)?style\s*=\s*["'"'"']' <<< "$CONTENT")

[ -z "$STYLE_BLOCK" ] && [ -z "$INLINE_STYLE" ] && exit 0

REASON="CSS is forbidden in Vue components ($FILE)."
[ -n "$STYLE_BLOCK" ]  && REASON+=" <style> block detected."
[ -n "$INLINE_STYLE" ] && REASON+=" style attribute detected."

jq -n --arg reason "$REASON" '{
  hookSpecificOutput: {
    hookEventName: "PreToolUse",
    permissionDecision: "deny",
    permissionDecisionReason: $reason
  }
}'
