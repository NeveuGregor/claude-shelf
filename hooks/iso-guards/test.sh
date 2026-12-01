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
# Test bench for the iso-guards brick (iso_pre.sh, iso_post.sh, iso_stop.sh,
# new_file_encoding.sh). Runs the hooks from this directory on forged payloads, in a
# throwaway directory, with a clean environment. Every deny path is hit at least once,
# next to legitimate cases that must pass. ISO-8859-1 and UTF-8 fixtures are built byte
# for byte with printf escapes.
#
# Usage: bash test.sh
# Exit code: 0 if everything passes, 1 otherwise.

set -u

HERE=$(cd "$(dirname "$0")" && pwd)
for tool in jq iconv file; do
  command -v "$tool" >/dev/null 2>&1 || { echo "$tool is required." >&2; exit 1; }
done

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/tmp" "$T/home" "$T/work"
PASS=0; FAIL=0

ok() { echo "  OK  $1"; PASS=$((PASS+1)); }
ko() { echo "  KO  $1"; FAIL=$((FAIL+1)); }

# run <hook> <payload> [VAR=value ...]: clean environment, sets OUT and RC.
# The working directory is RUN_CWD (default: the throwaway directory).
run() {
  local hook=$1 payload=$2; shift 2
  OUT=$(cd "${RUN_CWD:-$T/work}" && printf '%s' "$payload" \
    | env -i PATH="$PATH" HOME="$T/home" TMPDIR="$T/tmp" "$@" bash "$HERE/$hook" 2>&1)
  RC=$?
}

# rc <label> <exit code> <hook> <payload> [VAR=value ...]
rc() {
  local label=$1 want=$2 hook=$3 payload=$4; shift 4
  run "$hook" "$payload" "$@"
  if [ "$RC" -eq "$want" ]; then ok "$label"; else ko "$label (wanted exit $want, got $RC) :: ${OUT:0:140}"; fi
}

# pre <label> <deny|pass> <payload> [VAR=value ...]: iso_pre.sh answers with a JSON deny.
pre() {
  local label=$1 want=$2 payload=$3 got; shift 3
  run iso_pre.sh "$payload" "$@"
  if grep -q '"deny"' <<< "$OUT"; then got=deny; else got=pass; fi
  if [ "$got" = "$want" ]; then ok "$label"; else ko "$label (wanted $want, got $got) :: ${OUT:0:140}"; fi
}

edit_p()  { jq -cn --arg fp "$1" --arg o "$2" --arg n "$3" '{tool_name:"Edit",tool_input:{file_path:$fp,old_string:$o,new_string:$n}}'; }
write_p() { jq -cn --arg fp "$1" --arg c "$2" '{tool_name:"Write",tool_input:{file_path:$fp,content:$c}}'; }
file_p()  { jq -cn --arg fp "$1" '{tool_name:"Edit",tool_input:{file_path:$fp}}'; }
created() { jq -cn --arg fp "$1" --arg t "$2" '{tool_name:"Write",tool_input:{file_path:$fp},tool_response:{type:$t}}'; }
enc()     { file -b --mime-encoding "$1"; }

FFFD=$'\xef\xbf\xbd'
R="$T/work/legacy"; mkdir -p "$R/dist"
printf '<?php $x = "caf\xe9 pr\xeat";\n' > "$R/iso.php"
printf '<?php $x = "caf\xc3\xa9";\n' > "$R/u8.php"
printf '<?php // \xef\xbf\xbd old\n' > "$R/keep.php"
printf '<?php $x = "caf\xef\xbf\xbd";\n' > "$R/broken.php"
printf '<?php $x = "caf\xe9";\n' > "$R/clean_iso.php"

echo "iso_pre.sh"
pre "denies Edit on an ISO-8859-1 file holding non-ASCII bytes" deny \
  "$(edit_p "$R/iso.php" 'x = ' 'y = ')" "ISO_GUARD_ROOTS=$R"
pre "denies a Write whose content carries U+FFFD" deny \
  "$(write_p "$R/u8.php" "a${FFFD}b")" "ISO_GUARD_ROOTS=$R"
pre "denies a Write of a new file whose content carries U+FFFD" deny \
  "$(write_p "$R/new.php" "a${FFFD}b")" "ISO_GUARD_ROOTS=$R"
pre "denies an Edit that adds U+FFFD" deny \
  "$(edit_p "$R/keep.php" "// ${FFFD} old" "// ${FFFD}${FFFD} new")" "ISO_GUARD_ROOTS=$R"
pre "denies an old_string with U+FFFD absent from the file" deny \
  "$(edit_p "$R/u8.php" "\$x = \"caf${FFFD}\";" "x")" "ISO_GUARD_ROOTS=$R"
pre "lets an ASCII Edit through on a UTF-8 file" pass \
  "$(edit_p "$R/u8.php" '$x = ' '$y = ')" "ISO_GUARD_ROOTS=$R"
pre "lets an existing U+FFFD be kept" pass \
  "$(edit_p "$R/keep.php" "// ${FFFD} old" "// ${FFFD} new")" "ISO_GUARD_ROOTS=$R"
pre "lets a Write of a new ASCII file through" pass \
  "$(write_p "$R/new.php" '<?php echo 1;')" "ISO_GUARD_ROOTS=$R"
pre "ignores an ISO-8859-1 file outside the roots" pass \
  "$(edit_p "$R/iso.php" 'x = ' 'y = ')" "ISO_GUARD_ROOTS=$T/elsewhere"
mkdir -p "$R-other"; cp "$R/iso.php" "$R-other/iso.php"
pre "ignores a sibling directory sharing the root's prefix" pass \
  "$(edit_p "$R-other/iso.php" 'x = ' 'y = ')" "ISO_GUARD_ROOTS=$R"
pre "ignores a payload without file_path" pass \
  '{"tool_name":"Bash","tool_input":{"command":"ls"}}' "ISO_GUARD_ROOTS=$R"
pre "covers the second root of a list" deny \
  "$(edit_p "$R/iso.php" 'x = ' 'y = ')" "ISO_GUARD_ROOTS=$T/elsewhere $R"
pre "accepts a root written with a trailing slash" deny \
  "$(edit_p "$R/iso.php" 'x = ' 'y = ')" "ISO_GUARD_ROOTS=$R/"
pre "U+FFFD is refused in a bundle when no exclusion is set" deny \
  "$(write_p "$R/dist/b.js" "a${FFFD}b")" "ISO_GUARD_ROOTS=$R"
pre "ISO_GUARD_EXCLUDE lets U+FFFD through in a matching bundle" pass \
  "$(write_p "$R/dist/b.js" "a${FFFD}b")" "ISO_GUARD_ROOTS=$R" "ISO_GUARD_EXCLUDE=*/dist/*.js */vendor/*"
pre "ISO_GUARD_EXCLUDE does not hide an ISO file from the encoding check" deny \
  "$(edit_p "$R/iso.php" 'x = ' 'y = ')" "ISO_GUARD_ROOTS=$R" "ISO_GUARD_EXCLUDE=*/iso.php"
mkdir -p "$T/work/editdir"
printf '<?php $x = "caf\xc3\xa9";\n' > "$T/work/editdir/x.php"
pre "covers the iso-edit working-copy directory" deny \
  "$(write_p "$T/work/editdir/x.php" "a${FFFD}b")" "ISO_GUARD_ROOTS=$T/elsewhere" "ISO_GUARD_EDIT_DIR=$T/work/editdir"
RUN_CWD=$R pre "default scope: the current directory when nothing is set" deny \
  "$(edit_p "$R/iso.php" 'x = ' 'y = ')"
pre "default scope: CLAUDE_PROJECT_DIR when ISO_GUARD_ROOTS is unset" deny \
  "$(edit_p "$R/iso.php" 'x = ' 'y = ')" "CLAUDE_PROJECT_DIR=$R"
pre "the deny message points to the iso-edit skill" deny \
  "$(edit_p "$R/iso.php" 'x = ' 'y = ')" "ISO_GUARD_ROOTS=$R"
grep -q 'iso-edit' <<< "$OUT" && ok "deny message mentions iso-edit" || ko "deny message does not mention iso-edit"

echo "iso_post.sh"
rc "detects U+FFFD in an edited file" 2 iso_post.sh "$(file_p "$R/broken.php")" "ISO_GUARD_ROOTS=$R"
grep -q 'CORRUPTION DETECTED' <<< "$OUT" && ok "corruption message is explicit" || ko "corruption message missing"
rc "accepts a file without U+FFFD" 0 iso_post.sh "$(file_p "$R/u8.php")" "ISO_GUARD_ROOTS=$R"
rc "accepts a clean ISO-8859-1 file" 0 iso_post.sh "$(file_p "$R/clean_iso.php")" "ISO_GUARD_ROOTS=$R"
rc "ignores a corrupted file outside the roots" 0 iso_post.sh "$(file_p "$R/broken.php")" "ISO_GUARD_ROOTS=$T/elsewhere"
printf 'var r="\xef\xbf\xbd";\n' > "$R/dist/app.js"
rc "detects U+FFFD in a bundle when no exclusion is set" 2 iso_post.sh "$(file_p "$R/dist/app.js")" "ISO_GUARD_ROOTS=$R"
rc "ISO_GUARD_EXCLUDE skips a matching bundle" 0 iso_post.sh "$(file_p "$R/dist/app.js")" "ISO_GUARD_ROOTS=$R" "ISO_GUARD_EXCLUDE=*/dist/*.js"
printf '<?php $x = "caf\xef\xbf\xbd";\n' > "$T/work/editdir/broken.php"
rc "covers the iso-edit working-copy directory" 2 iso_post.sh "$(file_p "$T/work/editdir/broken.php")" "ISO_GUARD_ROOTS=$T/elsewhere" "ISO_GUARD_EDIT_DIR=$T/work/editdir"
rc "ignores a missing file" 0 iso_post.sh "$(file_p "$R/missing.php")" "ISO_GUARD_ROOTS=$R"
RUN_CWD=$R rc "default scope: the current directory when nothing is set" 2 iso_post.sh "$(file_p "$R/broken.php")"

echo "iso_stop.sh"
# One throwaway root per case, and a session marker aged by one minute so that the file
# written for the case counts as modified during the turn.
stop_case() { # <case> <bytes of f.php> ; sets SR and SID
  SR="$T/stop/$1"; SID="s-$1"
  mkdir -p "$SR"; printf '%b' "$2" > "$SR/f.php"
  touch -d '-1 minute' "$T/tmp/claude-iso-stop-$SID"
}
stop_rc() { # <label> <exit code> [VAR=value ...]
  local label=$1 want=$2; shift 2
  rc "$label" "$want" iso_stop.sh "{\"session_id\":\"$SID\"}" "ISO_GUARD_ROOTS=$SR" "$@"
}
stop_case fffd '<?php $x = "caf\xef\xbf\xbd";\n'
stop_rc "reports a U+FFFD written during the turn" 2
grep -q 'POSSIBLE ENCODING CORRUPTION' <<< "$OUT" && ok "stop message names the problem" || ko "stop message missing"
stop_rc "does not report again at the next Stop (marker advanced)" 0
stop_case mixed '<?php $x = "caf\xe9 and caf\xc3\xa9";\n'
stop_rc "reports an ISO file that received UTF-8" 2
stop_case active '<?php $x = "caf\xef\xbf\xbd";\n'
rc "lets the continuation it triggered through (stop_hook_active)" 0 iso_stop.sh \
  "{\"session_id\":\"$SID\",\"stop_hook_active\":true}" "ISO_GUARD_ROOTS=$SR"
stop_case iso '<?php $x = "caf\xe9";\n'
stop_rc "lets a clean ISO-8859-1 file through" 0
stop_case utf8 '<?php $x = "caf\xc3\xa9";\n'
stop_rc "lets a clean UTF-8 file through" 0
stop_case bundle 'x\n'
mkdir -p "$SR/dist"; printf 'var r="\xef\xbf\xbd";\n' > "$SR/dist/app.js"
stop_rc "reports U+FFFD in a bundle when no exclusion is set" 2
stop_case bundle2 'x\n'
mkdir -p "$SR/dist"; printf 'var r="\xef\xbf\xbd";\n' > "$SR/dist/app.js"
stop_rc "ISO_GUARD_EXCLUDE lets U+FFFD through in a matching bundle" 0 "ISO_GUARD_EXCLUDE=*/dist/*.js"
stop_case entries '<?php $x = "caf\xef\xbf\xbd";\n'
mkdir -p "$SR/CVS"; touch -d '-30 seconds' "$SR/f.php"
printf '/f.php/1.1/%s//\n' "$(LC_ALL=C TZ=UTC date -r "$SR/f.php" '+%a %b %e %H:%M:%S %Y')" > "$SR/CVS/Entries"
stop_rc "skips a file still dated as in CVS/Entries (fresh from an update)" 0
stop_case outside '<?php $x = "caf\xef\xbf\xbd";\n'
mkdir -p "$T/stop/empty"
rc "ignores a file outside the roots" 0 iso_stop.sh "{\"session_id\":\"$SID\"}" "ISO_GUARD_ROOTS=$T/stop/empty"
stop_case link '<?php $x = "caf\xef\xbf\xbd";\n'
ln -s "$SR" "$T/stop/link"
rc "follows a root given as a symbolic link" 2 iso_stop.sh "{\"session_id\":\"$SID\"}" "ISO_GUARD_ROOTS=$T/stop/link"
stop_case default '<?php $x = "caf\xef\xbf\xbd";\n'
rc "default scope: CLAUDE_PROJECT_DIR when ISO_GUARD_ROOTS is unset" 2 iso_stop.sh \
  "{\"session_id\":\"$SID\"}" "CLAUDE_PROJECT_DIR=$SR"
# First Stop of a session (no marker yet): starts one hour back, or from the canary key.
stop_old() { # <case> <age of f.php>
  SR="$T/stop/$1"; SID="s-$1"; mkdir -p "$SR"
  printf '<?php $x = "caf\xef\xbf\xbd";\n' > "$SR/f.php"; touch -d "$2" "$SR/f.php"
}
stop_old first '-3 hours'
stop_rc "first Stop without canary key ignores a file older than one hour" 0
stop_old key '-3 hours'
mkdir -p "$T/canary"; touch -d '-5 hours' "$T/canary/.key-$SID"
stop_rc "first Stop starts from the canary key when it exists" 2 "CANARY_HANDOFF_DIR=$T/canary"

# Under a real CVS: throwaway local repository, no server, one checkout per case. The
# starting revision of old.php already holds U+FFFD; the prepared file is aged by 30 s so
# that it no longer looks like it came out of an update.
if command -v cvs >/dev/null 2>&1; then
  FF="$T/cvs"; mkdir -p "$FF/imp/proj"
  printf '<?php // \xef\xbf\xbd 2002\n$a = 1;\n' > "$FF/imp/proj/old.php"
  printf '<?php\n$a = 1;\n' > "$FF/imp/proj/clean.php"
  cvsx() { env HOME="$T/home" cvs "$@"; }   # no ~/.cvsrc of the caller
  cvsx -Q -d "$FF/root" init
  ( cd "$FF/imp/proj" && cvsx -Q -d "$FF/root" import -m init proj vendor start >/dev/null )
  cvs_case() { # <case> <exit code> <label> <prepare function>
    SID="s-cvs-$1"; SR="$FF/co-$1/proj"
    mkdir -p "$FF/co-$1"; ( cd "$FF/co-$1" && cvsx -Q -d "$FF/root" checkout proj >/dev/null )
    ( cd "$SR" && "$4" )
    touch -d '-1 minute' "$T/tmp/claude-iso-stop-$SID"
    stop_rc "$3" "$2"
  }
  prep_old() { touch -d '-30 seconds' old.php; }
  prep_added() { printf '$b = "\xef\xbf\xbd";\n' >> clean.php; touch -d '-30 seconds' clean.php; }
  prep_new() { printf '<?php $x = "\xef\xbf\xbd";\n' > fresh.php; cvsx -Q add fresh.php 2>/dev/null; }
  cvs_case old 0 "lets a U+FFFD already in the CVS revision through" prep_old
  cvs_case added 2 "reports a U+FFFD added to a CVS-tracked file" prep_added
  cvs_case new 2 "reports U+FFFD in a file added to CVS but not committed yet" prep_new
else
  echo "  --  CVS cases skipped: cvs is not installed"
fi

echo "new_file_encoding.sh"
NF="$T/work/newfiles"; mkdir -p "$NF"
nf_file() { printf "$2" > "$NF/$1"; touch -d '2020-01-01 10:00:00' "$NF/$1"; }
nf_file a.php '<?php\n$a = "caf\xc3\xa9";\n'
rc "converts a created .php file from UTF-8" 0 new_file_encoding.sh "$(created "$NF/a.php" create)" "ISO_GUARD_ROOTS=$NF"
[ "$(enc "$NF/a.php")" = iso-8859-1 ] && ok "the .php file is now ISO-8859-1" || ko "the .php file was not converted to ISO-8859-1"
[ "$(date -r "$NF/a.php" +%F)" = 2020-01-01 ] && ok "the modification time is preserved" || ko "the modification time changed"
LC_ALL=C grep -q $'caf\xe9' "$NF/a.php" && ok "the accent is the single ISO byte e9" || ko "the accent was not converted to e9"
nf_file b.php '<?php\n// dash \xe2\x80\x94 and \xe2\x82\xac\n'
rc "reports characters transliterated by iconv" 2 new_file_encoding.sh "$(created "$NF/b.php" create)" "ISO_GUARD_ROOTS=$NF"
[ "$(enc "$NF/b.php")" = us-ascii ] && ok "the file is converted despite characters outside ISO-8859-1" || ko "a file with characters outside ISO-8859-1 was not converted"
nf_file c.php '<?php\n$a = "caf\xc3\xa9";\n'
rc "ignores a Write over an existing file (type update)" 0 new_file_encoding.sh "$(created "$NF/c.php" update)" "ISO_GUARD_ROOTS=$NF"
[ "$(enc "$NF/c.php")" = utf-8 ] && ok "an existing file stays untouched" || ko "an existing file was touched"
nf_file d.php '<?php\n$a = "caf\xc3\xa9";\n'
rc "ignores a file outside the roots" 0 new_file_encoding.sh "$(created "$NF/d.php" create)" "ISO_GUARD_ROOTS=$T/elsewhere"
[ "$(enc "$NF/d.php")" = utf-8 ] && ok "a file outside the roots stays untouched" || ko "a file outside the roots was touched"
nf_file e.xml '<?xml version="1.0" encoding="iso-8859-1"?>\n<a>caf\xc3\xa9</a>\n'
rc "converts a .xml that declares iso-8859-1" 0 new_file_encoding.sh "$(created "$NF/e.xml" create)" "ISO_GUARD_ROOTS=$NF"
[ "$(enc "$NF/e.xml")" = iso-8859-1 ] && ok "the .xml file is now ISO-8859-1" || ko "the .xml file was not converted"
nf_file f.xml '<?xml version="1.0" encoding="utf-8"?>\n<a>caf\xc3\xa9</a>\n'
rc "leaves a .xml that declares UTF-8" 0 new_file_encoding.sh "$(created "$NF/f.xml" create)" "ISO_GUARD_ROOTS=$NF"
[ "$(enc "$NF/f.xml")" = utf-8 ] && ok "the UTF-8 .xml stays untouched" || ko "the UTF-8 .xml was converted"
nf_file g.txt 'caf\xc3\xa9\n'
rc "leaves a file whose extension is not listed" 0 new_file_encoding.sh "$(created "$NF/g.txt" create)" "ISO_GUARD_ROOTS=$NF"
[ "$(enc "$NF/g.txt")" = utf-8 ] && ok "an unlisted extension stays untouched" || ko "an unlisted extension was converted"
nf_file h.inc 'caf\xc3\xa9\n'
rc "default extension list does not cover .inc" 0 new_file_encoding.sh "$(created "$NF/h.inc" create)" "ISO_GUARD_ROOTS=$NF"
[ "$(enc "$NF/h.inc")" = utf-8 ] && ok ".inc stays untouched by default" || ko ".inc was converted by default"
rc "ISO_GUARD_NEW_EXT adds an extension" 0 new_file_encoding.sh "$(created "$NF/h.inc" create)" "ISO_GUARD_ROOTS=$NF" "ISO_GUARD_NEW_EXT=php inc"
[ "$(enc "$NF/h.inc")" = iso-8859-1 ] && ok ".inc is converted once listed" || ko ".inc was not converted once listed"
nf_file i.php '<?php\necho 1;\n'
rc "leaves a pure ASCII .php alone" 0 new_file_encoding.sh "$(created "$NF/i.php" create)" "ISO_GUARD_ROOTS=$NF"
nf_file j.php '<?php\n$a = "caf\xc3\xa9";\n'
RUN_CWD=$NF rc "default scope: the current directory when nothing is set" 0 new_file_encoding.sh "$(created "$NF/j.php" create)"
[ "$(enc "$NF/j.php")" = iso-8859-1 ] && ok "default scope converts the file" || ko "default scope did not convert the file"

echo "Result: $PASS OK, $FAIL failure(s)"
[ "$FAIL" -eq 0 ]
