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
# Snapshot of a change for /review-panel: creates the review folder, writes change.diff
# in it (raw VCS bytes, no re-encoding: ISO-8859-1 and other legacy encodings stay as
# they are) and state.json, and sets the active-review pointer read by the
# review-panel-guard hook (review_panel_guard.sh).
# A script rather than typed commands: a Bash hook may rewrite `git diff` into a
# compacted output, and the Write tool would re-encode the diff.
#
# Usage: snapshot.sh <session_id> <slug> [file ...]   (no file: everything tracked)
#        snapshot.sh --dir <session_id> <folder>      (resume, change.diff already there)
# Output: line 1 = absolute folder, then "<agent> <model>" per reviewer.
# CVS: read-only (diff), never writes.
#
# Variables (override them in the "env" block of settings.json; keep them identical to
# the ones the review-panel-guard hook sees):
#   CLAUDE_REVIEWS_DIR   default $HOME/.local/state/claude-reviews
#   REVIEW_PANEL_AGENTS  default "sentinel code-reviewer cynic"

set -u
CLAUDE_REVIEWS_DIR="${CLAUDE_REVIEWS_DIR:-$HOME/.local/state/claude-reviews}"
REVIEW_PANEL_AGENTS="${REVIEW_PANEL_AGENTS:-sentinel code-reviewer cynic}"

die() { printf 'snapshot: %s\n' "$*" >&2; exit 1; }
inside() { case "$(realpath -m "$1")/" in "$(realpath -m "$2")"/*) return 0 ;; esac; return 1; }

REUSE=""
[ "${1:-}" = "--dir" ] && { REUSE=1; shift; }
SID="${1:-}"
# A failed ${CLAUDE_SESSION_ID} substitution arrives here verbatim: flat refusal.
case "$SID" in ''|*[!A-Za-z0-9-]*) die "invalid session_id: \"$SID\"" ;; esac

case "$CLAUDE_REVIEWS_DIR" in /*) ;; *) die "CLAUDE_REVIEWS_DIR must be absolute: $CLAUDE_REVIEWS_DIR" ;; esac
inside "$CLAUDE_REVIEWS_DIR" /var/www && die "CLAUDE_REVIEWS_DIR under a web-served directory (/var/www)"

# Checkout root: CVS (we go up as long as the parent is under CVS), otherwise git.
VCS=""; TOP="$PWD"
if [ -d CVS ]; then
  VCS=cvs
  while [ -d "$TOP/../CVS" ]; do TOP=$(cd "$TOP/.." && pwd); done
elif T=$(git rev-parse --show-toplevel 2>/dev/null); then
  VCS=git; TOP="$T"
fi
[ -n "$VCS" ] && inside "$CLAUDE_REVIEWS_DIR" "$TOP" && die "CLAUDE_REVIEWS_DIR inside the source tree ($TOP)"

# Reviewers: the agent's file in the project, otherwise the global one (same precedence
# as Claude Code). A missing agent stops everything before any write. A reviewer must be
# able to write its review file: an agent whose `tools:` line lacks Write would end up
# "missing" at collection time, so refuse it here. The review-panel-guard hook is what
# makes granting Write safe (the agent can write only its own review file).
# shortcut: only a comma-separated `tools:` line is checked, not a YAML list; upgrade if needed.
ROSTER=""
for A in $REVIEW_PANEL_AGENTS; do
  F="$TOP/.claude/agents/$A.md"
  [ -f "$F" ] || F="$HOME/.claude/agents/$A.md"
  [ -f "$F" ] || die "agent not found: $A (looked in $TOP/.claude/agents and ~/.claude/agents)"
  TOOLS=$(sed -n '2,/^---$/{s/^tools: *//p}' "$F" | head -n 1)
  if [ -n "$TOOLS" ] && ! grep -qE '(^|[, ])(Write|\*)([, ]|$)' <<< "$TOOLS"; then
    die "agent without the Write tool: $A ($F) has \"tools: $TOOLS\"; add Write, it must write its review file"
  fi
  ROSTER+="$A $(sed -n '2,/^---$/{s/^model: *//p}' "$F" | head -n 1)"$'\n'
done

state() { # $1 = folder: initial state.json and active-review pointer
  jq -n --arg r "$REVIEW_PANEL_AGENTS" \
    '{stage: "review", reviews: ($r | split(" ") | map(select(. != "") | {(.): "pending"}) | add)}' \
    > "$1/state.json" || die "cannot write: $1/state.json"
  mkdir -p "$CLAUDE_REVIEWS_DIR/.active"
  printf '%s\n' "$1" > "$CLAUDE_REVIEWS_DIR/.active/$SID"
  printf '%s\n%s' "$1" "$ROSTER"
}

if [ -n "$REUSE" ]; then
  D="${2:-}"; D="${D%/}"
  case "$D" in "$CLAUDE_REVIEWS_DIR"/*) ;; *) die "folder outside $CLAUDE_REVIEWS_DIR: $D" ;; esac
  case "/$D/" in */../*) die "folder containing .. refused: $D" ;; esac
  [ -s "$D/change.diff" ] || die "change.diff missing or empty in $D"
  state "$D"
  exit 0
fi

[ -n "$VCS" ] && [ "$#" -ge 2 ] || die "usage: snapshot.sh <session_id> <slug> [file ...], from a CVS or git checkout"
SLUG=$(printf '%s' "$2" | tr -c 'A-Za-z0-9._-' '-' | cut -c1-40)
shift 2

TMP=$(mktemp) || die "mktemp failed"
trap 'rm -f "$TMP"' EXIT

# Paths relative to the root: CVS refuses absolute paths.
FILES=()
for f in "$@"; do
  r=$(realpath -m --relative-to="$TOP" "$f")
  case "$r" in ../*|..) die "outside the checkout: $f" ;; esac
  FILES+=("$r")
done

cd "$TOP" || die "root not accessible: $TOP"
tracked() {
  if [ "$VCS" = cvs ]; then
    grep -q "^/$(basename "$1")/" "$(dirname "$1")/CVS/Entries" 2>/dev/null
  else
    git ls-files --error-unmatch -- "$1" >/dev/null 2>&1
  fi
}
vcsdiff() { # rc 0 = identical, 1 = differences, above = error
  # -N: an added file (cvs add, not yet committed) comes out in full, instead of
  # "no comparison available" with no diff line at all.
  if [ "$VCS" = cvs ]; then cvs -q diff -uN "$@"; else git diff HEAD -- "$@"; fi
}

if [ "${#FILES[@]}" -eq 0 ]; then
  if [ "$VCS" = cvs ]; then
    # The "? file" lines (untracked) are not part of the diff.
    vcsdiff | LC_ALL=C grep -v '^? ' >> "$TMP"
    [ "${PIPESTATUS[0]}" -le 1 ] || die "cvs diff failed"
    printf '%s\n' "snapshot: files not tracked by CVS not included: pass them as arguments" >&2
  else
    vcsdiff >> "$TMP" || die "git diff failed"
    while IFS= read -r -d '' f; do
      diff -u --label /dev/null --label "b/$f" /dev/null "$f" >> "$TMP"
    done < <(git ls-files -z --others --exclude-standard)
  fi
else
  for f in "${FILES[@]}"; do
    if tracked "$f"; then
      vcsdiff "$f" >> "$TMP"; [ $? -le 1 ] || die "diff failed: $f"
    elif [ -f "$f" ]; then
      diff -u --label /dev/null --label "b/$f" /dev/null "$f" >> "$TMP"
    else
      die "not found: $f"
    fi
  done
fi
[ -s "$TMP" ] || die "no change to review"

BASE="$CLAUDE_REVIEWS_DIR/$(basename "$TOP")/$(date +%Y%m%d-%H%M)-${SLUG:-change}"
D="$BASE"; n=2
while [ -e "$D" ]; do D="$BASE-$n"; n=$((n + 1)); done
mkdir -p "$D" || die "cannot create: $D"
cp "$TMP" "$D/change.diff" || die "cannot write: $D/change.diff"
printf 'snapshot: change.diff, %s file(s), %s line(s)\n' \
  "$(grep -c '^+++ ' "$D/change.diff")" "$(wc -l < "$D/change.diff")" >&2
state "$D"
