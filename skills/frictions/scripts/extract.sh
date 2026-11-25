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
# Friction dump for /frictions: reads the transcripts in ~/.claude/projects (main
# sessions and subagents) over N days and outputs only aggregates and the words typed
# by the user. tool_result bodies (web pages, client code, configs) never come out:
# that is where a prompt injection would get in.
# Also left out: <pasted_content> blocks, <system-reminder>s, isMeta messages, the first
# message of each session (the task statement), and the prompts sent to subagents
# (written by the orchestrator, not by the user).
#
# Usage: extract.sh <session_id> [days]   (default 30; the current session is excluded)
# Output: text report on stdout. Read-only.

set -u
die() { printf 'frictions: %s\n' "$*" >&2; exit 1; }

SID="${1:-}"
DAYS="${2:-30}"
# A failed ${CLAUDE_SESSION_ID} substitution arrives here verbatim: refuse outright.
case "$SID" in ''|*[!A-Za-z0-9-]*) die "invalid session_id: \"$SID\"" ;; esac
case "$DAYS" in ''|*[!0-9]*) die "invalid number of days: \"$DAYS\"" ;; esac
command -v jq >/dev/null 2>&1 || die "jq is required"

CLAUDE_DIR="${CLAUDE_HOME:-$HOME/.claude}"
PROJ="$CLAUDE_DIR/projects"
[ -d "$PROJ" ] || die "not found: $PROJ"
MAX_MSG=400
MAX_REJ=40

# TSV records: dedup key, type, session, project, origin, then:
#   M text | I 1 | H hook tool reason commands | R tool reason
# A resumed session copies the lines of the old one, uuid included: the key (uuid, plus
# tool_use_id for a tool result) counts them only once.
read -r -d '' FILTER <<'JQ'
def txt: if type == "string" then . elif type == "array" then map(.text? // "") | join(" ") else "" end;
def flat: gsub("\\s+"; " ") | sub("^ "; "") | sub(" $"; "");
def clean: gsub("<pasted_content[^>]*>[\\s\\S]*?</pasted_content[^>]*>"; " [pasted] ")
  | gsub("<system-reminder>[\\s\\S]*?</system-reminder>"; " ") | flat;
def rec($t; $k): "\($k)\t\($t)\t\($sid)\t\($proj)\t\($origin)\t";
# Command name of each segment of the first line, nothing else: the rest, written by
# the model, may repeat an injected text, and the following lines of a heredoc carry
# content (a secret alone on its line would pass for a verb).
def verbs: (split("\n")[0] // "" | gsub("'[^']*'|\"[^\"]*\""; "''")) as $l
  | [$l | splits("&&|\\|\\||[;|]") | flat | split(" ")
     | if (.[0] // "" | IN("do", "then", "else", "elif", "if", "while", "until", "!", "time", "sudo")) then .[1:] else . end
     | .[0] // "" | select(test("^([a-z][a-z0-9_.-]*|/[A-Za-z0-9_./-]+)$") and (IN("for", "in", "done", "fi", "case", "esac") | not))
     | split("/") | last]
  | unique | .[0:8] | join(" ");

(map(select(.type == "assistant") | .message.content[]? | select(.type? == "tool_use")
     | {(.id): {n: .name, c: (if .name == "Bash" then (.input.command? // "" | tostring) else "" end)}}) | add // {}) as $tools
| (if $origin == "main" then
    [ .[] | . as $l
      | (if .type == "user" and (.isMeta | not) and (.isCompactSummary | not) and (.origin == null or .origin.kind? == "human") then
           (.message.content
            | if type == "string" then .
              elif type == "array" and (map(.type) | index("tool_result") | not) then map(select(.type == "text") | .text) | join(" ")
              else empty end)
         elif .type == "attachment" and .attachment.type? == "queued_command" and .attachment.origin.kind? == "human"
              and (.attachment.prompt | type) == "string" then .attachment.prompt
         else empty end)
      | {k: ($l.uuid // ""), t: .} ]
    | .[1:]
    | map(.t |= clean | select(.t != "" and .t != "[pasted]" and (.t | test("^<[A-Za-z_-]+[ >/]") | not)))
    | .[] | if (.t | startswith("[Request interrupted")) then rec("I"; .k) + "1" else rec("M"; .k) + .t[0:200] end
  else empty end),
  (.[] | . as $l | select(.type == "user" and (.message.content | type) == "array") | .message.content[]
   # Harness-produced errors only, anchored at the start: a web page quoting these
   # phrases passes itself off neither as a hook nor as the user.
   | select(.type? == "tool_result" and .is_error == true) | (.content | txt) as $c
   | ($tools[.tool_use_id // ""] // {n: "?", c: ""}) as $tool
   | (if $l.uuid then "\($l.uuid):\(.tool_use_id // "")" else "" end) as $k
   | if ($c | test("^(<tool_use_error>)?[A-Za-z]+:[^ ]+ hook error: \\[")) then
       ($c | capture("hook error: \\[(?<cmd>[^\\]]*)\\]: (?<why>.*)")) as $m
       | rec("H"; $k) + "\($m.cmd | split("/") | last | split(" ") | last)\t\($tool.n)\t\($m.why | flat | gsub("[0-9a-f]{8,}"; "…") | .[0:60])\t\($tool.c | verbs)"
     elif $tool.n != "AskUserQuestion" and ($c | startswith("The user doesn't want to proceed with this tool use")) then
       rec("R"; $k) + "\($tool.n)\t\(($c | capture("the user said:\\s*(?<r>[\\s\\S]*)").r) // "" | flat | .[0:200])"
     else empty end)
JQ

PREFIX="${HOME//\//-}"
D=$(mktemp -d)
trap 'rm -rf "$D"' EXIT
T="$D/rec"
NMAIN=0 NSUB=0 NERR=0 OLDEST=""
# Most recent first: the truncation at MAX_MSG keeps the freshest.
while read -r TS F; do
  case "$F" in
    "$PROJ/$SID.jsonl"|"$PROJ"/*/"$SID".jsonl|"$PROJ"/*/"$SID"/*) continue ;;
    */subagents/agent-*.jsonl)
      ORIGIN=$(jq -r '.agentType // "subagent"' "${F%.jsonl}.meta.json" 2>/dev/null || echo subagent)
      S=${F%/subagents/*}; S=${S##*/}; NSUB=$((NSUB + 1)) ;;
    *) ORIGIN=main; S=$(basename "$F" .jsonl); NMAIN=$((NMAIN + 1)) ;;
  esac
  OLDEST=$TS
  P=${F#"$PROJ"/}; P=${P%%/*}; P=${P#"$PREFIX"}; P=${P#-}
  jq -rs --arg sid "${S:0:8}" --arg proj "${P:-~}" --arg origin "$ORIGIN" "$FILTER" "$F" 2>/dev/null >> "$D/raw" \
    || NERR=$((NERR + 1))
done < <(find "$PROJ" -name '*.jsonl' \( -path '*/subagents/agent-*' -o -regex "$PROJ/[^/]*/[^/]*\.jsonl" \) -mtime -"$DAYS" -printf '%T@ %p\n' | sort -rn)
touch "$D/raw"
awk -F'\t' '$1 == "" || !seen[$1]++' "$D/raw" | cut -f2- > "$T"

echo "# Frictions — $DAYS days ($(date -d "-$DAYS days" +%F) → $(date +%F))"
echo "Sessions read: $NMAIN main, $NSUB subagents. Current session excluded."
[ "$NERR" -gt 0 ] && echo "Unreadable transcripts, skipped: $NERR."
# Claude Code purges old transcripts: the actual period may be shorter.
[ -n "$OLDEST" ] && echo "Oldest transcript read: $(date -d "@${OLDEST%.*}" +%F)."
echo
echo "## Current inventory"
# Guards can also live in the managed settings (which cannot be bypassed).
echo "hooks: $(for S in "$CLAUDE_DIR"/settings.json "$CLAUDE_DIR"/settings.local.json /etc/claude-code/managed-settings.json; do
  [ -r "$S" ] && jq -r '.hooks // {} | .. | .command? // empty' "$S"
done | grep -o '[A-Za-z0-9_-]*\.sh' | sort -u | tr '\n' ' ')"
for D in skills agents commands; do
  [ -d "$CLAUDE_DIR/$D" ] && echo "$D: $(find "$CLAUDE_DIR/$D" -mindepth 1 -maxdepth 1 ! -name '.*' -printf '%f\n' | sed 's/\.md$//' | sort | tr '\n' ' ')"
done
echo
echo "## Hook denials (occurrences, sessions, hook [tools ; origin:denials] reason)"
# Detail on a second line, glued by a tab for the duration of the sort.
awk -F'\t' 'function add(a, k, x) { if (x != "" && index(" " a[k] " ", " " x " ") == 0) a[k] = a[k] (a[k] ? " " : "") x }
$1 == "H" {
  k = $5 FS $7; n[k]++
  if (!((k, $2) in s)) { s[k, $2] = 1; ns[k]++; if (ns[k] <= 5) add(ids, k, $2) }
  add(o, k, $4); oc[k, $4]++; add(t, k, $6); add(p, k, $3)
  m = split($8, v, " "); for (i = 1; i <= m; i++) add(c, k, v[i])
} END { for (k in n) { split(k, a, FS)
  m = split(o[k], ol, " "); os = ""; for (i = 1; i <= m; i++) os = os (i > 1 ? " " : "") ol[i] ":" oc[k, ol[i]]
  printf "%4d %4d  %s [%s ; %s] %s\t           sessions: %s%s ; projects: %s ; commands: %s\n", n[k], ns[k], a[1], t[k], os, a[2],
    ids[k], (ns[k] > 5 ? " (+" ns[k] - 5 ")" : ""), p[k], (c[k] ? c[k] : "-") } }' "$T" | sort -rn | tr '\t' '\n'
echo
echo "## Tool calls rejected by the user"
awk -F'\t' '$1 == "R" { n[$5]++; tot++ } END { if (tot) { printf "%d rejections:", tot; for (k in n) printf " %s %d", k, n[k]; print "" } else print "none" }' "$T"
awk -F'\t' '$1 == "R" && $6 != "" { printf "- %s %s [%s ; %s] %s\n", $2, $3, $5, $4, $6 }' "$T" | head -n "$MAX_REJ"
echo
echo "## Interruptions by the user"
awk -F'\t' '$1 == "I" { tot++; if (!($2 in s)) { s[$2] = 1; ns++ } } END { printf "%d in %d sessions\n", tot, ns }' "$T"
echo
NMSG=$(awk -F'\t' '$1 == "M" { n++ } END { print n + 0 }' "$T")
echo "## Typed messages, excluding each session's first message, most recent first: $NMSG$([ "$NMSG" -gt "$MAX_MSG" ] && echo ", only the $MAX_MSG most recent shown")"
awk -F'\t' '$1 == "M" { printf "%s %s | %s\n", $2, $3, $5 }' "$T" | head -n "$MAX_MSG"
