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
# SessionStart: sets the context canary (see canary_stop.sh for the check).
#
# Principle: a 6-word session password is injected into the context at the start of
# the session. Every $CANARY_EVERY answers, canary_stop.sh asks for ONE of the words,
# never the same one twice: the answer therefore never puts the full password back
# into the recent context (otherwise the canary would revive itself at every check
# and survive even a compaction).
#
# Depending on .source:
#  - startup / clear: new password. Only salted hashes are stored, in
#    $CANARY_SECRETS_DIR/<session_id> (out of Claude's read reach).
#  - clear: also re-injects the handoff left by canary_stop.sh (or by /handoff).
#  - resume: nothing if the state already exists (the password is in the transcript).
#  - compact: NOTHING. Re-injecting here would resurrect the canary right after the
#    very event it is meant to detect.
#
# Variables (override them in the "env" block of settings.json):
#   CANARY_SECRETS_DIR  default $HOME/.claude-secrets/canary
#   CANARY_HANDOFF_DIR  default $HOME/.local/state/claude-canary

CANARY_SECRETS_DIR="${CANARY_SECRETS_DIR:-$HOME/.claude-secrets/canary}"
CANARY_HANDOFF_DIR="${CANARY_HANDOFF_DIR:-$HOME/.local/state/claude-canary}"

INPUT=$(cat)
SID=$(jq -r '.session_id // empty' <<< "$INPUT")
SOURCE=$(jq -r '.source // "startup"' <<< "$INPUT")
CWD=$(jq -r '.cwd // empty' <<< "$INPUT")

# The session_id is used as a file name: refuse anything that is not a UUID.
case "$SID" in ''|*[!A-Za-z0-9-]*) exit 0 ;; esac

[ "$SOURCE" = "compact" ] && exit 0

umask 077
mkdir -p "$CANARY_SECRETS_DIR" "$CANARY_HANDOFF_DIR/archive" 2>/dev/null || exit 0
chmod 700 "$CANARY_SECRETS_DIR" 2>/dev/null
STATE="$CANARY_SECRETS_DIR/$SID"

[ "$SOURCE" = "resume" ] && [ -s "$STATE" ] && exit 0

# Housekeeping: states and archived handoffs older than 30 days.
find "$CANARY_SECRETS_DIR" -maxdepth 1 -type f -mtime +30 -delete 2>/dev/null
find "$CANARY_HANDOFF_DIR/archive" -maxdepth 1 -type f -mtime +30 -delete 2>/dev/null
find "$CANARY_HANDOFF_DIR" -maxdepth 1 -type f -name '.key-*' -mtime +30 -delete 2>/dev/null

# Lowercase ASCII nouns with a single spelling: an answer with a variant spelling
# would be a false dead canary (the hash does not forgive).
WORDS=(anchor tree beacon boat candle compass mist cactus canoe map beaver
  cherry camel thistle cicada lemon bugle hill raven rope shell crab crystal
  dolphin dune ink cliff falcon fennel felt flame flute forge hornet pebble
  giraffe glacier pomegranate cricket hammock owl jasmine lantern lavender ivy
  otter moon marmot gale mill gull ship cloud olive storm nettle seal panda
  parchment pelican lighthouse brush dugout feather pepper meadow raft fox rock
  reed hourglass saffron fir willow trail syrup drum tiger linden barrel torrent
  turtle toucan tulip vanilla orchard violin volcano)

mapfile -t PICK < <(printf '%s\n' "${WORDS[@]}" | shuf -n 6)
[ "${#PICK[@]}" -eq 6 ] || exit 0

SALT=$(head -c 16 /dev/urandom | od -An -tx1 | tr -d ' \n')
HASHES=()
for w in "${PICK[@]}"; do
  HASHES+=("$(printf '%s:%s' "$SALT" "$w" | sha256sum | cut -d' ' -f1)")
done

# Handoff key: launch directory (the one /clear brings back here), plus the id of the
# background job, which is stable across /clear: with both launched from the same
# directory, two jobs neither overwrite nor pick up each other's handoffs.
SLUG=$(printf '%s' "$CWD" | sed 's#[^A-Za-z0-9._-]#_#g')
JOB=${CLAUDE_JOB_DIR:-}; JOB=${JOB##*/}
case "$JOB" in *[!A-Za-z0-9-]*) JOB= ;; esac
KEY="$SLUG${JOB:+.job-$JOB}"

TMP=$(mktemp "$STATE.XXXXXX") || exit 0
jq -n --arg cwd "$CWD" --arg key "$KEY" --arg salt "$SALT" --arg created "$(date -Iseconds)" \
  '{v: 1, created: $created, cwd: $cwd, key: $key, salt: $salt,
    hashes: $ARGS.positional, revealed: [], phase: "idle",
    count: 0, postponed: 0, asked: null, probe_line: 0}' \
  --args "${HASHES[@]}" > "$TMP" && mv "$TMP" "$STATE" || { rm -f "$TMP"; exit 0; }

# Key for /handoff, whose `!pwd` would follow the session's cd. The vault is off
# limits to it: copy outside the vault, per session (CLAUDE_CODE_SESSION_ID).
printf '%s\n' "$KEY" > "$CANARY_HANDOFF_DIR/.key-$SID"

CTX="[Context canary] Password of this session, 6 words in order: 1. ${PICK[0]}, 2. ${PICK[1]}, 3. ${PICK[2]}, 4. ${PICK[3]}, 5. ${PICK[4]}, 6. ${PICK[5]}.
Rules: never repeat these words on your own, never write them to any file, summary or compaction. From time to time a hook will ask you for word #K: answer then with only the line \"CANARY: <word>\", from memory, without searching any file."

# Handoff of the previous session, left by canary_stop.sh or by /handoff.
HANDOFF="$CANARY_HANDOFF_DIR/handoff-$KEY.md"
MECH="$CANARY_HANDOFF_DIR/handoff-$KEY.mech.md"

if [ "$SOURCE" = "clear" ] && { [ -s "$HANDOFF" ] || [ -s "$MECH" ]; }; then
  # The mechanical extract only exists when the canary died; without it, this is a
  # voluntary handoff (/handoff), not a degraded context.
  if [ -s "$MECH" ]; then
    CTX+=$'\n\n'"[Handoff] The previous session stopped because its context was degraded."
  else
    CTX+=$'\n\n'"[Handoff] The previous session left a handoff (/handoff) before /clear."
  fi
  CTX+=" Here is its handoff: resume the work from it, and check in the code anything it marks as uncertain."
  # Proof of reading: the systemMessage only proves that the hook ran.
  CTX+=" Start your first reply with the line \"Handoff resumed: <goal of the task in one sentence>\"."
  [ -s "$HANDOFF" ] && CTX+=$'\n\n'"$(cat "$HANDOFF")"
  [ -s "$MECH" ] && CTX+=$'\n\n'"$(cat "$MECH")"
  STAMP=$(date +%Y%m%d-%H%M%S)
  [ -e "$HANDOFF" ] && mv "$HANDOFF" "$CANARY_HANDOFF_DIR/archive/handoff-$KEY-$STAMP.md"
  [ -e "$MECH" ] && mv "$MECH" "$CANARY_HANDOFF_DIR/archive/handoff-$KEY-$STAMP.mech.md"
  # additionalContext is invisible in the UI: without this message, nothing says the
  # handoff was picked up, and the session only restarts at the first message.
  MSG="[Canary] Handoff resumed, archived in $CANARY_HANDOFF_DIR/archive. Send a message (\"resume\") to restart the work."
elif [ "$SOURCE" = "startup" ]; then
  # New session started without /clear: mention the handoff without injecting it, it
  # may concern another task. Failing that, the last archived one: /clear archives it
  # as soon as it injects it, even if the session that follows is quit without a word.
  # Strict timestamped pattern: a neighbouring directory (slug followed by "-x") must not match.
  # The one of another job launched from the same directory counts too: the most recent wins.
  TS='[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]-[0-9][0-9][0-9][0-9][0-9][0-9]'
  FOUND=$(ls -t "$CANARY_HANDOFF_DIR"/handoff-"$SLUG"{,.job-*}.md 2>/dev/null | grep -v '\.mech\.md$' | head -1)
  NOTE=
  [ -s "$FOUND" ] || { FOUND=$(ls -t "$CANARY_HANDOFF_DIR"/archive/handoff-"$SLUG"{,.job-*}-$TS.md 2>/dev/null | head -1); NOTE=" (already re-injected by a previous /clear)"; }
  if [ -s "$FOUND" ] && [ -n "$(find "$FOUND" -mmin -1440 2>/dev/null)" ]; then
    CTX+=$'\n\n'"[Handoff] A handoff less than 24 h old exists for this directory$NOTE: $FOUND. Read it only if the user resumes that work."
    MSG="[Canary] Handoff less than 24 h old available$NOTE: $FOUND"
  fi
fi

jq -n --arg c "$CTX" --arg m "${MSG:-}" \
  '{hookSpecificOutput: {hookEventName: "SessionStart", additionalContext: $c}}
   + (if $m == "" then {} else {systemMessage: $m} end)'
exit 0
