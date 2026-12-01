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
# Output contract of the /review-panel reviewers.
#   PreToolUse SubagentHandback: during an active review, refuses the hand-back once
#                  as long as review-<agent>.md is missing or its first line is not
#                  "VERDICT: PASS" or "VERDICT: CHANGES". This is the real checkpoint:
#                  the subagent ends with that call, and a SubagentStop block comes
#                  after it, without restarting it (observed in practice). Outside a
#                  review: no-op.
#   SubagentStop : same check, as a fallback for a subagent that ends without
#                  SubagentHandback (the only documented mechanism).
#   PreToolUse edit: an agent of REVIEW_PANEL_AGENTS writes only its own review file
#                  in the active folder; any other file is refused, manual calls
#                  included. Its Bash is not covered.
#
# Active review: the pointer $CLAUDE_REVIEWS_DIR/.active/<session_id>, set by
# /review-panel (snapshot.sh), designates a folder whose state.json carries stage
# "review" and a reviews.<agent> key. /review-panel closes it by moving stage to
# done/incomplete, without rm.
#
# Variables (override them in the "env" block of settings.json, same values as for snapshot.sh):
#   CLAUDE_REVIEWS_DIR   default $HOME/.local/state/claude-reviews
#   REVIEW_PANEL_AGENTS  default "sentinel code-reviewer cynic"

CLAUDE_REVIEWS_DIR="${CLAUDE_REVIEWS_DIR:-$HOME/.local/state/claude-reviews}"
REVIEW_PANEL_AGENTS="${REVIEW_PANEL_AGENTS:-sentinel code-reviewer cynic}"

INPUT=$(cat)
EVENT=$(jq -r '.hook_event_name // empty' <<< "$INPUT")
AGENT=$(jq -r '.agent_type // empty' <<< "$INPUT")
SID=$(jq -r '.session_id // empty' <<< "$INPUT")

# Main session: no agent_type, nothing to guard.
[ -n "$AGENT" ] || exit 0

DIR=""
case "$SID" in ''|*[!A-Za-z0-9-]*) ;; *)
  D=$(head -n 1 "$CLAUDE_REVIEWS_DIR/.active/$SID" 2>/dev/null)
  case "$D" in "$CLAUDE_REVIEWS_DIR"/*)
    jq -e --arg a "$AGENT" '.stage == "review" and (.reviews | has($a))' \
      "$D/state.json" >/dev/null 2>&1 && DIR="$D"
  esac
esac

contract_gap() { # deviation from the output contract, empty if it is met
  local f="$DIR/review-$AGENT.md"
  if [ ! -f "$f" ]; then
    echo "Output contract not met: write $f, first line exactly \"VERDICT: PASS\" or \"VERDICT: CHANGES\""
  elif ! head -n 1 "$f" 2>/dev/null | grep -qE '^VERDICT: (PASS|CHANGES)$'; then
    echo "Output contract not met: the first line of $f must be exactly \"VERDICT: PASS\" or \"VERDICT: CHANGES\"; rewrite the file"
  fi
}

TOOL=$(jq -r '.tool_name // empty' <<< "$INPUT")

case "$EVENT:$TOOL" in
  PreToolUse:SubagentHandback)
    [ -n "$DIR" ] || exit 0
    MSG=$(contract_gap)
    [ -n "$MSG" ] || exit 0
    # A single retry per subagent: beyond that, /review-panel records the gap.
    AID=$(jq -r '.agent_id // empty' <<< "$INPUT")
    case "$AID" in ''|*[!A-Za-z0-9_-]*) exit 0 ;; esac
    MARK="$CLAUDE_REVIEWS_DIR/.active/$SID.$AID.retry"
    [ -e "$MARK" ] && exit 0
    : > "$MARK"
    printf '%s\n' "Report refused. $MSG, then call SubagentHandback again." >&2
    exit 2
    ;;
  PreToolUse:*)
    case " $REVIEW_PANEL_AGENTS " in *" $AGENT "*) ;; *) exit 0 ;; esac
    FILE=$(jq -r '.tool_input.file_path // .tool_input.notebook_path // empty' <<< "$INPUT")
    [ -n "$DIR" ] && [ "$FILE" = "$DIR/review-$AGENT.md" ] && exit 0
    if [ -n "$DIR" ]; then
      printf '%s\n' "Write refused: during a review, $AGENT writes only $DIR/review-$AGENT.md, never code." >&2
    else
      printf '%s\n' "Write refused: outside a review, $AGENT writes no file: answer directly." >&2
    fi
    exit 2
    ;;
  SubagentStop:*)
    [ -n "$DIR" ] || exit 0
    [ "$(jq -r '.stop_hook_active // false' <<< "$INPUT")" = "true" ] && exit 0
    MSG=$(contract_gap)
    [ -n "$MSG" ] || exit 0
    MSG="$MSG, then finish."
    # Non-empty stdout: exit 2 + empty stdout + stderr mentioning a missing file is
    # downgraded to a non-blocking error (hooks doc, SubagentStop).
    jq -n --arg r "$MSG" '{decision: "block", reason: $r}'
    printf '%s\n' "$MSG" >&2
    exit 2
    ;;
esac

exit 0
