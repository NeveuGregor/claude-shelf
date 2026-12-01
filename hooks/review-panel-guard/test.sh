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
# Test bench for review_panel_guard.sh (output contract of the /review-panel reviewers)
# and for the snapshot script of the review-panel skill that feeds it.
#
# Simulates the SubagentStop and PreToolUse events (edit, SubagentHandback) in a
# temporary HOME, with a disposable review folder: no real state is read or modified.
# Claude Code's own behaviour (the actual retry of the subagent) is not simulated.
#
# The snapshot part runs on a disposable git repository, and on a disposable CVS
# repository when `cvs` is installed. It also feeds the guard with the folder and the
# pointer snapshot.sh wrote: that is the contract between the skill and the hook.
#
# Usage: bash test.sh [hook_dir] [snapshot.sh]
#        (defaults: the directory of this script, ../../skills/review-panel/scripts/snapshot.sh)
# Exit code: 0 if everything passes, 1 otherwise.

set -u

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
HOOK_DIR=$(cd "${1:-$HERE}" && pwd) || exit 1
SNAP="${2:-$HERE/../../skills/review-panel/scripts/snapshot.sh}"
[ -f "$HOOK_DIR/review_panel_guard.sh" ] || { echo "Not found: $HOOK_DIR/review_panel_guard.sh" >&2; exit 1; }
command -v jq >/dev/null 2>&1 || { echo "jq is required." >&2; exit 1; }

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT

# Isolation: temporary HOME, review folder and roster reset to their defaults.
export HOME="$T/home"
unset CLAUDE_REVIEWS_DIR REVIEW_PANEL_AGENTS
mkdir -p "$HOME"

H="$HOOK_DIR/review_panel_guard.sh"
ROOT="$HOME/.local/state/claude-reviews"
SID=cafecafe-0000-4000-8000-000000000001
DIR="$ROOT/proj/20261020-0900-test"
mkdir -p "$DIR" "$ROOT/.active"
PASS=0; FAIL=0

ok()    { echo "  OK    $1"; PASS=$((PASS+1)); }
ko()    { echo "  KO    $1"; FAIL=$((FAIL+1)); }
check() { if eval "$2"; then ok "$1"; else ko "$1"; fi; }

state() { # $1 = stage
  jq -n --arg s "$1" '{stage:$s, reviews:{"sentinel":"pending","code-reviewer":"pending","cynic":"pending"}}' > "$DIR/state.json"
}
active() { echo "$DIR" > "$ROOT/.active/$SID"; }
substop() { # $1 = agent, $2 = stop_hook_active; sets OUT, ERR, RC
  OUT=$(jq -nc --arg s "$SID" --arg a "$1" --argjson h "$2" \
    '{session_id:$s, hook_event_name:"SubagentStop", agent_id:"x1", agent_type:$a, stop_hook_active:$h, last_assistant_message:"done"}' \
    | bash "$H" 2>"$T/err"); RC=$?
  ERR=$(cat "$T/err")
}
write() { # $1 = agent (empty = main session), $2 = file; sets RC, ERR
  jq -nc --arg s "$SID" --arg a "$1" --arg f "$2" \
    '{session_id:$s, hook_event_name:"PreToolUse", tool_name:"Write", tool_input:{file_path:$f, content:"x"}}
     + (if $a == "" then {} else {agent_id:"x1", agent_type:$a} end)' \
    | bash "$H" >/dev/null 2>"$T/err"; RC=$?
  ERR=$(cat "$T/err")
}
handback() { # $1 = agent, $2 = agent_id; sets RC, ERR
  jq -nc --arg s "$SID" --arg a "$1" --arg i "$2" \
    '{session_id:$s, hook_event_name:"PreToolUse", tool_name:"SubagentHandback", tool_input:{message:"report"}, agent_id:$i, agent_type:$a}' \
    | bash "$H" >/dev/null 2>"$T/err"; RC=$?
  ERR=$(cat "$T/err")
}

echo "SubagentStop"
state review; active
printf 'VERDICT: CHANGES\n\n## Findings\n1. a.php:3 SQL injection\n' > "$DIR/review-sentinel.md"
substop sentinel false
check "valid file: lets the agent stop" '[ $RC -eq 0 ] && [ -z "$OUT" ]'

substop code-reviewer false
check "missing file: exit 2" '[ $RC -eq 2 ]'
check "missing file: decision block on stdout" '[ "$(jq -r .decision <<< "$OUT")" = block ]'
check "missing file: stderr message names the file" 'grep -q "review-code-reviewer.md" <<< "$ERR"'
check "missing file: no \"No such file\" wording (downgrade)" '! grep -qi "no such file" <<< "$ERR$OUT"'

printf 'VERDICT: OK\n' > "$DIR/review-cynic.md"
substop cynic false
check "invalid first line: exit 2" '[ $RC -eq 2 ] && grep -q "first line" <<< "$ERR"'
printf 'VERDICT: PASS\r\n' > "$DIR/review-cynic.md"
substop cynic false
check "first line with CRLF: exit 2" '[ $RC -eq 2 ]'

substop code-reviewer true
check "stop_hook_active: lets the agent stop (a single retry)" '[ $RC -eq 0 ]'
substop Explore false
check "agent outside the roster: no-op" '[ $RC -eq 0 ]'
state done
substop code-reviewer false
check "stage done: no-op" '[ $RC -eq 0 ]'
rm "$ROOT/.active/$SID"; state review
substop code-reviewer false
check "no pointer (manual call): no-op" '[ $RC -eq 0 ]'
echo "$T/elsewhere" > "$ROOT/.active/$SID"; mkdir -p "$T/elsewhere"; cp "$DIR/state.json" "$T/elsewhere/"
substop code-reviewer false
check "pointer outside CLAUDE_REVIEWS_DIR: no-op" '[ $RC -eq 0 ]'

echo "PreToolUse (edit)"
active
write code-reviewer "$DIR/review-code-reviewer.md"
check "reviewer writes its own file: allowed" '[ $RC -eq 0 ]'
write code-reviewer "$DIR/review-sentinel.md"
check "reviewer writes another one's file: refused" '[ $RC -eq 2 ]'
write code-reviewer "$DIR/../review-code-reviewer.md"
check "reviewer writes through ..: refused" '[ $RC -eq 2 ]'
write sentinel "$HOME/project/classes/notice.class.php"
check "reviewer writes code: refused" '[ $RC -eq 2 ] && grep -q "never code" <<< "$ERR"'
state done
write code-reviewer "$DIR/review-code-reviewer.md"
check "reviewer outside a review: refused" '[ $RC -eq 2 ] && grep -q "outside a review" <<< "$ERR"'
write snipper "$HOME/project/classes/notice.class.php"
check "agent outside the roster: not concerned" '[ $RC -eq 0 ]'
write "" "$HOME/project/classes/notice.class.php"
check "main session: not concerned" '[ $RC -eq 0 ]'
REVIEW_PANEL_AGENTS="snipper" write snipper "$HOME/project/classes/notice.class.php"
check "REVIEW_PANEL_AGENTS override: the new agent is confined" '[ $RC -eq 2 ]'

echo "PreToolUse SubagentHandback"
state review; active
handback sentinel h1
check "valid review: report accepted" '[ $RC -eq 0 ]'
handback code-reviewer h2
check "missing review: report refused" '[ $RC -eq 2 ] && grep -q "review-code-reviewer.md" <<< "$ERR" && grep -q "SubagentHandback" <<< "$ERR"'
handback code-reviewer h2
check "missing review, 2nd hand-back of the same agent: accepted (a single retry)" '[ $RC -eq 0 ]'
handback code-reviewer h3
check "another subagent, same name: gets its own retry" '[ $RC -eq 2 ]'
printf 'VERDICT: OK\n' > "$DIR/review-cynic.md"
handback cynic h4
check "invalid first line: report refused" '[ $RC -eq 2 ]'
handback code-reviewer ""
check "agent_id missing: no block (anti-loop impossible)" '[ $RC -eq 0 ]'
handback Explore h5
check "agent outside the review: not concerned" '[ $RC -eq 0 ]'
state done
handback code-reviewer h6
check "stage done: report accepted" '[ $RC -eq 0 ]'

# snapshot.sh: tracked file, modified file, untracked file and a name with a space must
# all reach change.diff; roster and Write-tool checks; pointer and state.json shape.
# Run after the guard tests: snapshot writes its own active-review pointer.
if [ ! -f "$SNAP" ]; then
  echo "  --    snapshot not tested ($SNAP not found)"
else
  echo "snapshot.sh (git)"
  SNAPSID=cafecafe-0000-4000-8000-0000000000c5
  mkagent() { # $1 = name, $2 = optional tools line (empty: no tools line, i.e. inherits all)
    mkdir -p "$HOME/.claude/agents"
    { printf -- '---\nname: %s\nmodel: sonnet\n' "$1"; [ -n "${2:-}" ] && printf 'tools: %s\n' "$2"; printf -- '---\nbody\n'; } \
      > "$HOME/.claude/agents/$1.md"
  }
  mkagent sentinel "Read, Grep, Glob, Bash, Write"
  mkagent code-reviewer ""
  mkagent cynic "Read, Grep, Glob, Write"
  snap() { # $1 = repo dir, rest = files; sets SNAPOUT, SNAPDIR, SRC, DIFF, SNAPERR
    local repo=$1; shift
    SNAPOUT=$(cd "$repo" && bash "$SNAP" "$SNAPSID" essai "$@" 2>"$T/snap.err"); SRC=$?
    SNAPERR=$(cat "$T/snap.err")
    SNAPDIR=$(head -n 1 <<< "$SNAPOUT")
    DIFF=$(cat "$SNAPDIR/change.diff" 2>/dev/null)
  }
  G="$T/gitrepo"; mkdir -p "$G"
  ( cd "$G" && git init -q && git config user.email t@example.com && git config user.name t \
      && printf 'line 1\n' > modif.php && printf 'x\n' > "a b.css" && git add . && git commit -q -m init \
      && printf 'line 2\n' >> modif.php && printf 'y\n' >> "a b.css" && printf 'new\n' > neuf.php )

  snap "$G" modif.php neuf.php "a b.css"
  check "git: modified file in the diff" '[ $SRC -eq 0 ] && grep -q "^+line 2" <<< "$DIFF"'
  check "git: untracked file in the diff" 'grep -q "^+new" <<< "$DIFF"'
  check "git: name with a space in the diff" 'grep -q "^+y" <<< "$DIFF"'
  check "roster printed: one \"<agent> <model>\" line per reviewer" '[ "$(tail -n +2 <<< "$SNAPOUT")" = "$(printf "sentinel sonnet\ncode-reviewer sonnet\ncynic sonnet")" ]'
  check "state.json: stage review, every reviewer pending" '[ "$(jq -c . "$SNAPDIR/state.json")" = "{\"stage\":\"review\",\"reviews\":{\"sentinel\":\"pending\",\"code-reviewer\":\"pending\",\"cynic\":\"pending\"}}" ]'
  check "active-review pointer set to the folder" '[ "$(cat "$ROOT/.active/$SNAPSID")" = "$SNAPDIR" ]'
  snap "$G"
  check "git without argument: tracked change and untracked file in the diff" 'grep -q "^+line 2" <<< "$DIFF" && grep -q "^+new" <<< "$DIFF"'

  # Contract skill <-> hook: what snapshot.sh wrote must be what the guard reads.
  SID=$SNAPSID; DIR=$SNAPDIR
  write sentinel "$DIR/review-sentinel.md"
  check "snapshot -> guard: reviewer may write its review file" '[ $RC -eq 0 ]'
  write sentinel "$HOME/project/classes/notice.class.php"
  check "snapshot -> guard: reviewer may not write code" '[ $RC -eq 2 ]'
  handback cynic h7
  check "snapshot -> guard: hand-back without a review file is refused" '[ $RC -eq 2 ] && grep -q "review-cynic.md" <<< "$ERR"'
  printf 'VERDICT: PASS\n\n## Findings\nNone.\n' > "$DIR/review-cynic.md"
  handback cynic h8
  check "snapshot -> guard: hand-back with a valid review file is accepted" '[ $RC -eq 0 ]'
  SID=cafecafe-0000-4000-8000-000000000001

  mkagent cynic "Read, Grep, Glob"
  snap "$G" modif.php
  check "reviewer without the Write tool: snapshot refuses, naming the agent" '[ $SRC -ne 0 ] && [ -z "$SNAPOUT" ] && grep -q "cynic" <<< "$SNAPERR" && grep -q "Write" <<< "$SNAPERR"'
  mkagent cynic "Read, Grep, Glob, Write"
  mv "$HOME/.claude/agents/sentinel.md" "$T/sentinel.md.off"
  snap "$G" modif.php
  check "missing reviewer: snapshot refuses before any write" '[ $SRC -ne 0 ] && grep -q "agent not found: sentinel" <<< "$SNAPERR"'
  mv "$T/sentinel.md.off" "$HOME/.claude/agents/sentinel.md"
  CLAUDE_REVIEWS_DIR="$G/reviews" snap "$G" modif.php
  check "review folder inside the source tree: refused" '[ $SRC -ne 0 ] && grep -q "inside the source tree" <<< "$SNAPERR" && [ ! -e "$G/reviews" ]'
  CLAUDE_REVIEWS_DIR="relative/dir" snap "$G" modif.php
  check "relative CLAUDE_REVIEWS_DIR: refused" '[ $SRC -ne 0 ] && grep -q "must be absolute" <<< "$SNAPERR"'
  (cd "$G" && bash "$SNAP" 'not a uuid' essai modif.php >/dev/null 2>"$T/snap.err"); SRC=$?
  check "invalid session_id: refused" '[ $SRC -ne 0 ] && grep -q "invalid session_id" "$T/snap.err"'
  (cd "$G" && git checkout -q -- . && rm -f neuf.php)
  snap "$G"
  check "nothing to review: refused" '[ $SRC -ne 0 ] && grep -q "no change to review" <<< "$SNAPERR"'
  (cd "$T" && bash "$SNAP" "$SNAPSID" essai modif.php >/dev/null 2>"$T/snap.err"); SRC=$?
  check "outside a checkout: refused" '[ $SRC -ne 0 ] && grep -q "usage" "$T/snap.err"'

  echo "snapshot.sh --dir (resume)"
  RES="$ROOT/proj/resume-1"; mkdir -p "$RES"; printf 'diff --git a/x b/x\n' > "$RES/change.diff"
  OUT=$(cd "$G" && bash "$SNAP" --dir "$SNAPSID" "$RES" 2>"$T/snap.err"); SRC=$?
  check "--dir: folder re-used, state and pointer rewritten" '[ $SRC -eq 0 ] && [ "$(head -n 1 <<< "$OUT")" = "$RES" ] && [ "$(jq -r .stage "$RES/state.json")" = review ] && [ "$(cat "$ROOT/.active/$SNAPSID")" = "$RES" ]'
  (cd "$G" && bash "$SNAP" --dir "$SNAPSID" "$T/elsewhere" >/dev/null 2>"$T/snap.err"); SRC=$?
  check "--dir: folder outside CLAUDE_REVIEWS_DIR refused" '[ $SRC -ne 0 ] && grep -q "outside" "$T/snap.err"'
  (cd "$G" && bash "$SNAP" --dir "$SNAPSID" "$ROOT/proj/../../elsewhere" >/dev/null 2>"$T/snap.err"); SRC=$?
  check "--dir: folder with .. refused" '[ $SRC -ne 0 ] && grep -q "\.\." "$T/snap.err"'
  mkdir -p "$ROOT/proj/empty-1"
  (cd "$G" && bash "$SNAP" --dir "$SNAPSID" "$ROOT/proj/empty-1" >/dev/null 2>"$T/snap.err"); SRC=$?
  check "--dir: folder without change.diff refused" '[ $SRC -ne 0 ] && grep -q "change.diff missing" "$T/snap.err"'

  # snapshot.sh under CVS: a modified file, an added file (cvs add, not yet committed)
  # and a name with a space must all reach change.diff. Local CVS repository under $T:
  # no server, no real checkout.
  if command -v cvs >/dev/null 2>&1; then
    echo "snapshot.sh (CVS)"
    R="$T/cvsroot"; I="$T/cvsimport"; CO="$T/cvsco"
    mkdir -p "$I" "$CO"
    printf 'line 1\n' > "$I/modif.php"; printf 'x\n' > "$I/a b.css"
    cvs -Q -d "$R" init
    ( cd "$I" && cvs -Q -d "$R" import -m init proj kit start )
    ( cd "$CO" && cvs -Q -d "$R" checkout proj )
    ( cd "$CO/proj" && printf 'line 2\n' >> modif.php && printf 'y\n' >> "a b.css" \
        && printf 'new\n' > neuf.php && cvs -Q add neuf.php ) 2>/dev/null
    snap "$CO/proj" modif.php neuf.php "a b.css"
    check "CVS: modified file in the diff" '[ $SRC -eq 0 ] && grep -q "^+line 2" <<< "$DIFF"'
    check "CVS: added file (cvs add) in the diff" 'grep -q "^+new" <<< "$DIFF"'
    check "CVS: name with a space in the diff" 'grep -q "^+y" <<< "$DIFF"'
    snap "$CO/proj"
    check "CVS without argument: added file in the diff" 'grep -q "^+new" <<< "$DIFF"'
  else
    echo "  --    snapshot CVS not tested (cvs not installed)"
  fi
fi

echo
echo "Result: $PASS OK, $FAIL failure(s)"
[ "$FAIL" -eq 0 ]
