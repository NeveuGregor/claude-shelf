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
# Test bench for the context canary (canary_start.sh / canary_stop.sh / canary_compact.sh).
#
# Simulates the Claude Code events (SessionStart, Stop, PostCompact) and a JSONL
# transcript in a temporary HOME: no real state is read or modified, no notification
# is shown (notify-send is replaced by a stub).
#
# Usage: bash test.sh [hooks_dir]   (default: the directory of this script;
#        pass ~/.claude/hooks to check the installed copy)
# Exit code: 0 if everything passes, 1 otherwise.

set -u

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
HOOKS_SRC=$(cd "${1:-$HERE}" && pwd) || exit 1
for f in canary_start.sh canary_stop.sh canary_compact.sh; do
  [ -f "$HOOKS_SRC/$f" ] || { echo "Not found: $HOOKS_SRC/$f" >&2; exit 1; }
done
command -v jq >/dev/null 2>&1 || { echo "jq is required." >&2; exit 1; }

T=$(mktemp -d)
SID=cafecafe-0000-4000-8000-000000000001
SID2=cafecafe-0000-4000-8000-000000000002
SID4=cafecafe-0000-4000-8000-000000000004
trap 'rm -rf "$T" /tmp/claude-semgrep-queue-cafecafe-*' EXIT

# Isolation: temporary HOME, canary directories reset to their defaults, notify-send
# neutralised. CANARY_EVERY is forced (not merely removed): the scenarios count 15
# turns, whatever value the caller has set. CLAUDE_JOB_DIR is removed: we may be
# running inside Claude Code, which can set it.
export HOME="$T/home"
unset CANARY_SECRETS_DIR CANARY_HANDOFF_DIR CLAUDE_JOB_DIR
export CANARY_EVERY=15
mkdir -p "$HOME" "$T/bin"
printf '#!/bin/sh\nexit 0\n' > "$T/bin/notify-send"; chmod +x "$T/bin/notify-send"
export PATH="$T/bin:$PATH"

H="$HOOKS_SRC"
CWD="$HOME/project"
VAULT="$HOME/.claude-secrets/canary"
HDIR="$HOME/.local/state/claude-canary"
TR="$T/transcript.jsonl"; : > "$TR"
PASS=0; FAIL=0

ok()    { echo "  OK    $1"; PASS=$((PASS+1)); }
ko()    { echo "  KO    $1"; FAIL=$((FAIL+1)); }
check() { if eval "$2"; then ok "$1"; else ko "$1"; fi; }

start() { # $1 = source, $2 = session_id
  jq -nc --arg s "$2" --arg src "$1" --arg c "$CWD" --arg t "$TR" \
    '{session_id:$s, source:$src, cwd:$c, transcript_path:$t, hook_event_name:"SessionStart"}' \
    | bash "$H/canary_start.sh"
}
stop() { # $1 = session_id, $2 = stop_hook_active; sets OUT, ERR, RC
  OUT=$(jq -nc --arg s "$1" --argjson a "$2" --arg c "$CWD" --arg t "$TR" \
    '{session_id:$s, stop_hook_active:$a, cwd:$c, transcript_path:$t, hook_event_name:"Stop"}' \
    | bash "$H/canary_stop.sh" 2>"$T/err"); RC=$?
  ERR=$(cat "$T/err")
}
compact() { # $1 = session_id; sets OUT, RC
  OUT=$(jq -nc --arg s "$1" --arg c "$CWD" --arg t "$TR" \
    '{session_id:$s, cwd:$c, transcript_path:$t, hook_event_name:"PostCompact", trigger:"auto"}' \
    | bash "$H/canary_compact.sh"); RC=$?
}
user()  { jq -nc --arg x "$1" '{type:"user", message:{role:"user", content:$x}}' >> "$TR"; }
say()   { jq -nc --arg x "$1" '{type:"assistant", message:{role:"assistant", content:[{type:"text", text:$x}]}}' >> "$TR"; }
edit()  { jq -nc --arg p "$1" '{type:"assistant", message:{role:"assistant", content:[{type:"tool_use", name:"Edit", input:{file_path:$p}}]}}' >> "$TR"; }
phase() { jq -r .phase "$VAULT/$1"; }
word()  { sed -nE "s/.* $1\. ([a-z]+)[,.].*/\1/p" <<< "$CTX" | head -1; }
asked() { sed -nE 's/.*word #([0-9]).*/\1/p' <<< "$ERR"; }

echo "== Word list"
WL=$(sed -n '/^WORDS=(/,/)$/p' "$H/canary_start.sh" | sed 's/^WORDS=(//; s/)$//' | tr -s ' \n' '\n' | grep -v '^$')
check "word list: at least 6 words" '[ "$(wc -l <<< "$WL")" -ge 6 ]'
check "word list: lowercase a-z only (a hash does not forgive accents)" '! grep -qv "^[a-z]*$" <<< "$WL"'
check "word list: no duplicate" '[ -z "$(sort <<< "$WL" | uniq -d)" ]'

echo "== Session start"
user "Fix the SQL query of the advanced search in classes/search.class.php"
CTX=$(start startup "$SID" | jq -r .hookSpecificOutput.additionalContext)
check "6 words injected into the context" '[ -n "$(word 1)" ] && [ -n "$(word 6)" ] && [ -z "$(word 7)" ]'
check "the 6 words are distinct" '[ "$(for i in 1 2 3 4 5 6; do word $i; done | sort -u | wc -l)" = 6 ]'
check "session state created" '[ -s "$VAULT/$SID" ]'
check "vault is 700" '[ "$(stat -c %a "$VAULT")" = 700 ]'
check "state is 600" '[ "$(stat -c %a "$VAULT/$SID")" = 600 ]'
check "no plaintext word in the state" '! grep -q "$(word 3)" "$VAULT/$SID"'

echo "== Question at the 15th turn"
for i in $(seq 1 14); do say "answer $i"; stop "$SID" false; done
check "14 turns without blocking" '[ $RC -eq 0 ] && [ "$(phase $SID)" = idle ]'
stop "$SID" true
check "continuation from another hook not counted" '[ "$(jq -r .count "$VAULT/$SID")" = 14 ]'
stop "$SID" false
check "15th turn: question asked (exit 2)" '[ $RC -eq 2 ] && [ -n "$(asked)" ] && [ "$(phase $SID)" = probing ]'

echo "== Right answer (capital letter + non-breaking space)"
K=$(asked); W=$(word "$K")
say "$(printf 'CANARY\xc2\xa0: %s' "${W^}")"
stop "$SID" true
check "canary OK, back to idle" '[ $RC -eq 0 ] && [ "$(phase $SID)" = idle ] && grep -q "Canary OK" <<< "$OUT"'

echo "== Postponement during an analysis by another Stop hook (3 turns max)"
echo "$CWD/a.php" > "/tmp/claude-semgrep-queue-$SID"
for i in $(seq 1 15); do say "r$i"; stop "$SID" false; done
check "question postponed at the 15th turn" '[ $RC -eq 0 ] && [ "$(phase $SID)" = idle ]'
# The other hook, running in parallel, renames the queue as soon as it starts.
mv "/tmp/claude-semgrep-queue-$SID" "/tmp/claude-semgrep-queue-$SID.1"
stop "$SID" false; stop "$SID" false
check "still postponed (2nd and 3rd postponement), queue already taken by the other hook" '[ $RC -eq 0 ]'
stop "$SID" false
check "question forced after 3 postponements" '[ $RC -eq 2 ] && [ "$(phase $SID)" = probing ]'
rm -f "/tmp/claude-semgrep-queue-$SID" "/tmp/claude-semgrep-queue-$SID.1"

echo "== Interrupted question, then new turn"
K2=$(asked)
user "something else"; stop "$SID" false
check "the same question is asked again" '[ $RC -eq 2 ] && [ "$(asked)" = "$K2" ]'

echo "== Wrong answer: handoff"
edit "$CWD/classes/search.class.php"; edit "$CWD/includes/misc.inc.php"
say "CANARY: wrongword"
stop "$SID" true
check "handoff requested (exit 2), handoff skill format named" '[ $RC -eq 2 ] && grep -q "handoff" <<< "$ERR" && grep -q "tried and failed" <<< "$ERR" && [ "$(phase $SID)" = handoff ]'
MECH=$(ls "$HDIR/"*.mech.md 2>/dev/null)
check "handoff file name follows the handoff-<key>.md contract" '[ -n "$MECH" ] && [[ "$(basename "$MECH")" == handoff-*.mech.md ]] && grep -qF "$HDIR/handoff-" <<< "$ERR"'
check "mechanical extract: initial request" 'grep -q "advanced search" "$MECH"'
check "mechanical extract: modified files" 'grep -q "misc.inc.php" "$MECH" && grep -q "search.class.php" "$MECH"'
HANDOFF="${MECH%.mech.md}.md"
printf '# Handoff\nGoal: fix the query.\n' > "$HANDOFF"
stop "$SID" true
check "handoff written: canary dead, /clear message" '[ $RC -eq 0 ] && [ "$(phase $SID)" = dead ] && grep -q "/clear" <<< "$OUT"'
stop "$SID" false
check "non-blocking reminder afterwards" '[ $RC -eq 0 ] && grep -q "Canary dead" <<< "$OUT"'

echo "== /clear: handoff re-injected and archived"
CTX=$(start clear "$SID2" | jq -r .hookSpecificOutput.additionalContext)
check "handoff and extract in the new context" 'grep -q "Goal: fix the query" <<< "$CTX" && grep -q "misc.inc.php" <<< "$CTX"'
check "dead canary: degraded context announced" 'grep -q "context was degraded" <<< "$CTX"'
check "first-reply proof-of-reading requested" 'grep -q "Handoff resumed:" <<< "$CTX"'
check "handoff archived" '[ ! -e "$HANDOFF" ] && [ ! -e "$MECH" ] && [ "$(ls "$HDIR/archive" | wc -l)" = 2 ]'
check "new password" '[ -n "$(word 1)" ]'

echo "== Compaction and resume"
O=$(start compact "$SID2"); check "compact: nothing is re-injected" '[ -z "$O" ]'
O=$(start resume "$SID2"); check "resume with existing state: nothing" '[ -z "$O" ]'

echo "== Exhaustion of the 6 words (CANARY_EVERY=1)"
export CANARY_EVERY=1
: > "$TR"; user "long task"
for n in 1 2 3 4 5 6; do
  stop "$SID2" false; K=$(asked); say "CANARY: $(word "$K")"; stop "$SID2" true
done
check "6 checks passed" '[ "$(jq -r ".revealed | length" "$VAULT/$SID2")" = 6 ] && [ "$(phase $SID2)" = idle ]'
stop "$SID2" false
check "7th check: canary exhausted, handoff" '[ $RC -eq 2 ] && grep -q "exhausted" <<< "$ERR"'
export CANARY_EVERY=15

echo "== No answer on a continuation: handoff"
SIDD=cafecafe-0000-4000-8000-00000000000f
export CANARY_EVERY=1
: > "$TR"; user "task"
start startup "$SIDD" >/dev/null
stop "$SIDD" false
say "I do not remember anything"
stop "$SIDD" true
check "no CANARY line on a continuation: handoff, reason recorded in the extract" '[ $RC -eq 2 ] && [ "$(phase $SIDD)" = handoff ] && grep -q "answer: \"nothing\"" "$HDIR/handoff-$(jq -r .key "$VAULT/$SIDD").mech.md"'
export CANARY_EVERY=15

echo "== Voluntary /handoff then /clear"
SID3=cafecafe-0000-4000-8000-000000000003
rm -f "${HANDOFF%.md}.mech.md"   # left by the exhaustion above: without it, a voluntary handoff
printf '# Handoff\nGoal: voluntary handoff.\n' > "$HANDOFF"
CTX=$(start clear "$SID3" | jq -r .hookSpecificOutput.additionalContext)
check "voluntary handoff re-injected" 'grep -q "voluntary handoff" <<< "$CTX" && grep -q "left a handoff" <<< "$CTX"'
check "no degraded context announced" '! grep -q "degraded" <<< "$CTX"'
check "voluntary handoff archived" '[ ! -e "$HANDOFF" ] && grep -lq "voluntary handoff" "$HDIR/archive/"*'

echo "== PostCompact: question at the next Stop"
: > "$TR"; user "task before compaction"
CTX=$(start startup "$SID4" | jq -r .hookSpecificOutput.additionalContext)
say "r1"; stop "$SID4" false
echo "$CWD/a.php" > "/tmp/claude-semgrep-queue-$SID4"
compact "$SID4"
check "compaction: nothing on stdout" '[ $RC -eq 0 ] && [ -z "$OUT" ]'
check "state still 600" '[ "$(stat -c %a "$VAULT/$SID4")" = 600 ]'
say "r2"; stop "$SID4" false
check "Stop after compaction: question asked despite the queue" '[ $RC -eq 2 ] && [ -n "$(asked)" ] && [ "$(phase $SID4)" = probing ]'
rm -f "/tmp/claude-semgrep-queue-$SID4"
BEFORE=$(cat "$VAULT/$SID4"); compact "$SID4"
check "probing phase: state intact" '[ "$(cat "$VAULT/$SID4")" = "$BEFORE" ]'
compact cafecafe-0000-4000-8000-000000000009
check "compaction without state: ignored" '[ $RC -eq 0 ] && [ -z "$OUT" ] && [ ! -e "$VAULT/cafecafe-0000-4000-8000-000000000009" ]'
compact "../../etc"
check "compaction: invalid session_id ignored" '[ $RC -eq 0 ] && [ ! -e "$HOME/.claude-secrets/etc" ]'

echo "== Invalid inputs"
O=$(echo '{"session_id":"../../etc","source":"startup"}' | bash "$H/canary_start.sh")
check "invalid session_id refused" '[ -z "$O" ] && [ ! -e "$HOME/.claude-secrets/etc" ]'
stop cafecafe-0000-4000-8000-000000000009 false
check "session without state: ignored" '[ $RC -eq 0 ] && [ -z "$OUT" ]'

echo "== Visible feedback and archived handoff mentioned at startup"
SID5=cafecafe-0000-4000-8000-000000000005
SID6=cafecafe-0000-4000-8000-000000000006
ARCHIVE="$HDIR/archive"
printf '# Handoff\nGoal: resume after exit.\n' > "$HANDOFF"
O=$(start clear "$SID5")
check "/clear: handoff announced to the user" 'jq -r .systemMessage <<< "$O" | grep -q "Handoff resumed"'
# Neighbouring directory "project-9": sorts after the real archive, must not be picked.
echo neighbour > "$ARCHIVE/$(basename "${HANDOFF%.md}")-9-20991231-235959.md"
O=$(start startup "$SID6")
P=$(jq -r .hookSpecificOutput.additionalContext <<< "$O" | grep -o "$ARCHIVE/[^ ]*\.md")
check "startup: last archived handoff mentioned" 'grep -q "resume after exit" "$P" && jq -r .systemMessage <<< "$O" | grep -q "already re-injected"'

echo "== cd during the session: handoff keyed on the launch directory"
SID7=cafecafe-0000-4000-8000-000000000007
SID8=cafecafe-0000-4000-8000-000000000008
LAUNCH="$HOME"
EXPECT="$HDIR/handoff-$(printf '%s' "$LAUNCH" | sed 's#[^A-Za-z0-9._-]#_#g').md"
CWD="$LAUNCH"; : > "$TR"; user "task in a subdirectory"
start startup "$SID7" >/dev/null
check "launch directory key recorded for /handoff" '[ "$HDIR/handoff-$(cat "$HDIR/.key-$SID7").md" = "$EXPECT" ]'
# Contract with the handoff skill: its path.sh must resolve to the file the hooks use.
PATHSH="$HERE/../../skills/handoff/scripts/path.sh"
if [ -f "$PATHSH" ]; then
  PH=$(cd / && CLAUDE_CODE_SESSION_ID=$SID7 bash "$PATHSH")
  check "/handoff after a cd: skill path.sh gives the launch directory file" '[ "$PH" = "$EXPECT" ]'
else
  echo "  --    handoff skill path.sh not found ($PATHSH): contract not tested"
fi
CWD="$LAUNCH/work/api"
export CANARY_EVERY=1
say "r1"; stop "$SID7" false; say "CANARY: wrongword"; stop "$SID7" true
check "dead canary after a cd: handoff requested at the launch directory file" '[ $RC -eq 2 ] && grep -qF "$EXPECT" <<< "$ERR"'
check "extract: real directory kept" 'grep -qF "Directory: $CWD" "${EXPECT%.md}.mech.md"'
# Written where the hook asks for it, as the model would.
PH=$(grep -o "$HDIR/handoff-[^ ,]*\.md" <<< "$ERR" | head -1)
printf '# Handoff\nGoal: subdirectory.\n' > "$PH"
stop "$SID7" true
export CANARY_EVERY=15
CWD="$LAUNCH"
CTX=$(start clear "$SID8" | jq -r .hookSpecificOutput.additionalContext)
check "/clear from the launch directory: handoff re-injected" 'grep -q "Goal: subdirectory" <<< "$CTX"'

echo "== Background jobs launched from the same directory: each its own handoff"
SIDA=cafecafe-0000-4000-8000-00000000000a
SIDB=cafecafe-0000-4000-8000-00000000000b
SIDA2=cafecafe-0000-4000-8000-00000000000c
SIDB2=cafecafe-0000-4000-8000-00000000000d
SIDC=cafecafe-0000-4000-8000-00000000000e
kill_canary() { # $1 = session_id, $2 = job, $3 = working directory; sets PH
  export CLAUDE_JOB_DIR="$T/jobs/$2"
  CWD="$LAUNCH"; : > "$TR"; user "task of job $2"
  start startup "$1" >/dev/null
  CWD="$3"
  say "r1"; stop "$1" false; say "CANARY: wrongword"; stop "$1" true
  PH=$(grep -o "$HDIR/handoff-[^ ,]*\.md" <<< "$ERR" | head -1)
  printf '# Handoff\nGoal: job %s.\n' "$2" > "$PH"
  stop "$1" true
}
export CANARY_EVERY=1
kill_canary "$SIDA" aaaa1111 "$LAUNCH/work/api"; PHA=$PH
kill_canary "$SIDB" bbbb2222 "$LAUNCH/work/docs"; PHB=$PH
export CANARY_EVERY=15
check "two jobs: two handoff files" '[ -s "$PHA" ] && [ -s "$PHB" ] && [ "$PHA" != "$PHB" ]'
if [ -f "$PATHSH" ]; then
  PH=$(cd / && CLAUDE_CODE_SESSION_ID=$SIDA bash "$PATHSH")
  check "/handoff inside a job: the job's file" '[ "$PH" = "$PHA" ]'
fi
CWD="$LAUNCH"
export CLAUDE_JOB_DIR="$T/jobs/aaaa1111"
CTX=$(start clear "$SIDA2" | jq -r .hookSpecificOutput.additionalContext)
check "/clear of job A: its handoff, not B's" 'grep -q "Goal: job aaaa1111" <<< "$CTX" && ! grep -q "bbbb2222" <<< "$CTX"'
export CLAUDE_JOB_DIR="$T/jobs/bbbb2222"
CTX=$(start clear "$SIDB2" | jq -r .hookSpecificOutput.additionalContext)
check "/clear of job B: its handoff" 'grep -q "Goal: job bbbb2222" <<< "$CTX"'
export CLAUDE_JOB_DIR="$T/jobs/cccc3333"
O=$(start startup "$SIDC")
check "new job: handoff of another job of the directory mentioned" 'jq -r .systemMessage <<< "$O" | grep -q "\.job-"'
unset CLAUDE_JOB_DIR

echo
echo "Result: $PASS OK, $FAIL failure(s)"
[ "$FAIL" -eq 0 ]
