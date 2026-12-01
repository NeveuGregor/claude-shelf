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
# Stop: check of the context canary set by canary_start.sh.
#
# Per-session state machine, stored in $CANARY_SECRETS_DIR/<session_id>:
#   idle     -> counts turns; at the $CANARY_EVERY-th, asks the question (exit 2)
#   probing  -> reads the answer in the transcript and compares it to the hash
#               - right word : back to idle
#               - wrong word : handoff
#   handoff  -> the model has just written the handoff: warns the user, goes to dead
#   dead     -> non-blocking reminder at every turn: type /clear
#
# Why NOT the generic "stop_hook_active -> exit 0" guard used by other Stop hooks:
# the answer to the canary's question arrives precisely on a Stop where that flag is
# true, since this very hook blocked. The anti-loop therefore rests on the phase:
# every block advances the phase, no phase blocks twice in a row without changing state.
#
# Variables (override them in the "env" block of settings.json):
#   CANARY_SECRETS_DIR  default $HOME/.claude-secrets/canary
#   CANARY_HANDOFF_DIR  default $HOME/.local/state/claude-canary
#   CANARY_EVERY        default 15 (one question every N answers)

CANARY_SECRETS_DIR="${CANARY_SECRETS_DIR:-$HOME/.claude-secrets/canary}"
CANARY_HANDOFF_DIR="${CANARY_HANDOFF_DIR:-$HOME/.local/state/claude-canary}"
CANARY_EVERY="${CANARY_EVERY:-15}"

INPUT=$(cat)
SID=$(jq -r '.session_id // empty' <<< "$INPUT")
TRANSCRIPT=$(jq -r '.transcript_path // empty' <<< "$INPUT")
ACTIVE=$(jq -r '.stop_hook_active // false' <<< "$INPUT")
CWD=$(jq -r '.cwd // empty' <<< "$INPUT")

case "$SID" in ''|*[!A-Za-z0-9-]*) exit 0 ;; esac
STATE="$CANARY_SECRETS_DIR/$SID"
# No state: session opened before the canary was installed. Nothing to check.
[ -s "$STATE" ] || exit 0
S=$(cat "$STATE")
PHASE=$(jq -r '.phase // "idle"' <<< "$S")

umask 077

save() {
  local tmp
  tmp=$(mktemp "$STATE.XXXXXX") || return 1
  printf '%s\n' "$1" > "$tmp" && mv "$tmp" "$STATE" || rm -f "$tmp"
}

notify() {
  command -v notify-send >/dev/null 2>&1 \
    && notify-send -u critical -a "Claude Code" "Canary" "$1" >/dev/null 2>&1
  return 0
}

# Key set by canary_start.sh (launch directory + job): it is what /clear looks up,
# whereas the Stop event's .cwd follows the session's cd. State without a key: .cwd.
KEY=$(jq -r '.key // .cwd // empty' <<< "$S")
KEY=$(printf '%s' "${KEY:-$CWD}" | sed 's#[^A-Za-z0-9._-]#_#g')
HANDOFF="$CANARY_HANDOFF_DIR/handoff-$KEY.md"
MECH="$CANARY_HANDOFF_DIR/handoff-$KEY.mech.md"

ask() {
  # $1 = 0-based index of the requested word
  echo "Canary check: give word #$(( $1 + 1 )) of your session password. Answer with only the line \"CANARY: <word>\", from memory, without reading any file, then stop. We will resume normally afterwards." >&2
  exit 2
}

# Mechanical extract attached to the handoff: what the degraded model cannot forget
# because the hook takes it from the transcript, not from its memory.
write_mech() {
  local reason="$1" first files
  mkdir -p "$CANARY_HANDOFF_DIR/archive" 2>/dev/null
  # -c then head -n 1: a multi-line message stays on a single JSON line, we take the
  # whole first message. Cut to 2000 characters by jq (not head -c, which would split
  # a UTF-8 character in two).
  first=$(jq -R -c 'fromjson? | select(.type == "user")
            | .message.content
            | if type == "string" then . else ([.[]? | select(.type == "text") | .text] | join("\n")) end
            | select(length > 0) | select(startswith("<") | not) | .[0:2000]' "$TRANSCRIPT" 2>/dev/null \
          | head -n 1 | jq -r '.' 2>/dev/null)
  files=$(jq -R -r 'fromjson? | select(.type == "assistant") | .message.content[]?
            | select(.type == "tool_use")
            | select(.name == "Edit" or .name == "Write" or .name == "MultiEdit" or .name == "NotebookEdit")
            | .input.file_path // .input.notebook_path // empty' "$TRANSCRIPT" 2>/dev/null \
          | sort -u | sed 's/^/- /')
  {
    echo "## Mechanical extract (canary_stop.sh)"
    echo
    echo "- Date: $(date '+%Y-%m-%d %H:%M')"
    echo "- Session: $SID"
    echo "- Directory: $CWD"
    echo "- Reason: $reason"
    echo
    echo "### Initial request (start of the session's first message)"
    echo
    echo "${first:-(not found in the transcript)}"
    echo
    echo "### Files modified by Edit/Write (not counting changes made through Bash)"
    echo
    echo "${files:-(none)}"
  } > "$MECH"
}

handoff() {
  local reason="$1" intro
  write_mech "$reason"
  save "$(jq '.phase = "handoff" | .handoff_at = now' <<< "$S")"
  notify "Degraded context ($reason). Handoff being written."
  if [ "$2" = "exhausted" ]; then
    intro="Canary exhausted: the session is long and the context may degrade. Do not continue the task."
  else
    intro="Canary dead: your context is degraded. Do not continue the task."
  fi
  echo "$intro Write the handoff now in $HANDOFF, in the format of the handoff skill: goal, problem, key files, what was tried and failed, decisions and constraints, what is verified versus hypothesis, precise next step. Write only what you are sure of and flag explicitly what you doubt. Never put the canary words in it. Then stop." >&2
  exit 2
}

extract_answer() {
  local from="$1" a
  # Field supplied by recent Claude Code versions, if present.
  a=$(jq -r '.last_assistant_message // empty' <<< "$INPUT" 2>/dev/null)
  if [ -z "$a" ] && [ -r "$TRANSCRIPT" ]; then
    # fromjson?: a line still being written must not make us lose the rest.
    a=$(tail -n +"$(( from + 1 ))" "$TRANSCRIPT" | jq -R -r 'fromjson? | select(.type == "assistant")
          | .message.content[]? | select(.type == "text") | .text' 2>/dev/null)
  fi
  # Non-breaking spaces ("CANARY : word" typography) brought back to a plain space.
  sed 's/\xc2\xa0/ /g; s/\xe2\x80\xaf/ /g' <<< "$a" \
    | grep -oiE 'CANARY[[:space:]]*:[[:space:]]*[[:alpha:]-]+' | tail -n 1 \
    | sed -E 's/^[^:]*:[[:space:]]*//' | tr '[:upper:]' '[:lower:]'
}

case "$PHASE" in
  idle)
    # Continuation caused by another Stop hook (static analysis, linter): not a new
    # turn, we do not count it.
    [ "$ACTIVE" = "true" ] && exit 0

    COUNT=$(( $(jq -r '.count // 0' <<< "$S") + 1 ))
    if [ "$COUNT" -lt "$CANARY_EVERY" ]; then
      save "$(jq --argjson c "$COUNT" '.count = $c' <<< "$S")"
      exit 0
    fi

    # Optional coupling with another Stop hook that analyses files this turn and may
    # block in parallel: it queues the files in /tmp/claude-semgrep-queue-<session_id>
    # (a non-empty file, or renamed <file>.<timestamp> once taken: both names count).
    # We avoid mixing the two instructions, but for 3 turns at most, otherwise a session
    # that edits at every turn would never be checked. No such hook: no file, no effect.
    POSTPONED=$(jq -r '.postponed // 0' <<< "$S")
    SQ="/tmp/claude-semgrep-queue-$SID"
    if { [ -s "$SQ" ] || compgen -G "$SQ.*" >/dev/null; } && [ "$POSTPONED" -lt 3 ]; then
      save "$(jq --argjson c "$COUNT" '.count = $c | .postponed += 1' <<< "$S")"
      exit 0
    fi

    K=$(jq -r '[range(0; .hashes | length)] - .revealed | .[]' <<< "$S" | shuf -n 1)
    if [ -z "$K" ]; then
      handoff "canary exhausted, all 6 words have been asked" exhausted
    fi

    LINES=$(wc -l < "$TRANSCRIPT" 2>/dev/null || echo 0)
    save "$(jq --argjson k "$K" --argjson l "$LINES" \
      '.phase = "probing" | .asked = $k | .revealed += [$k] | .count = 0 | .postponed = 0 | .probe_line = $l' <<< "$S")"
    ask "$K"
    ;;

  probing)
    K=$(jq -r '.asked' <<< "$S")
    FROM=$(jq -r '.probe_line // 0' <<< "$S")

    # The transcript may not be written yet at the time of the Stop: a few short
    # attempts before concluding.
    ANSWER=""
    for _ in 1 2 3 4 5 6; do
      ANSWER=$(extract_answer "$FROM")
      [ -n "$ANSWER" ] && break
      sleep 0.5
    done

    if [ -z "$ANSWER" ] && [ "$ACTIVE" != "true" ]; then
      # No answer and no continuation: the question was interrupted (Esc) then the
      # user started a new turn. We ask the same question again.
      LINES=$(wc -l < "$TRANSCRIPT" 2>/dev/null || echo 0)
      save "$(jq --argjson l "$LINES" '.probe_line = $l' <<< "$S")"
      ask "$K"
    fi

    SALT=$(jq -r '.salt' <<< "$S")
    EXPECTED=$(jq -r --argjson k "$K" '.hashes[$k]' <<< "$S")
    GOT=$(printf '%s:%s' "$SALT" "$ANSWER" | sha256sum | cut -d' ' -f1)

    if [ -n "$ANSWER" ] && [ "$GOT" = "$EXPECTED" ]; then
      S=$(jq '.phase = "idle" | .asked = null' <<< "$S")
      save "$S"
      N=$(jq -r '.revealed | length' <<< "$S")
      jq -n --arg m "🐤 Canary OK (word #$(( K + 1 )), $N/6 words used)." '{systemMessage: $m}'
      exit 0
    fi

    handoff "word #$(( K + 1 )) wrong or missing (answer: \"${ANSWER:-nothing}\")"
    ;;

  handoff)
    save "$(jq '.phase = "dead"' <<< "$S")"
    if [ -s "$HANDOFF" ]; then
      MSG="🐤💀 Canary dead. Handoff written to $HANDOFF. Type /clear: it will be re-injected automatically into the new session."
    else
      MSG="🐤💀 Canary dead, but the model did not write the handoff. The mechanical extract ($MECH) will still be re-injected after /clear."
    fi
    notify "$MSG"
    jq -n --arg m "$MSG" '{systemMessage: $m}'
    exit 0
    ;;

  dead)
    [ "$ACTIVE" = "true" ] && exit 0
    jq -n --arg m "🐤💀 Canary dead: degraded context. Type /clear to restart from the handoff." '{systemMessage: $m}'
    exit 0
    ;;
esac

exit 0
