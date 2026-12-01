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
# Test bench for the vue-style-guard brick: forged Edit / Write / MultiEdit payloads in a
# throwaway directory, clean environment.
#
# Usage: bash test.sh
# Exit code: 0 if everything passes, 1 otherwise.

set -u

HERE=$(cd "$(dirname "$0")" && pwd)
command -v jq >/dev/null 2>&1 || { echo "jq is required." >&2; exit 1; }

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/home" "$T/work"
PASS=0; FAIL=0

ok() { echo "  OK  $1"; PASS=$((PASS+1)); }
ko() { echo "  KO  $1"; FAIL=$((FAIL+1)); }

# vue <label> <deny|pass> <payload> [VAR=value ...]: clean environment, sets OUT.
# The working directory is RUN_CWD (default: the throwaway directory).
vue() {
  local label=$1 want=$2 payload=$3 got; shift 3
  OUT=$(cd "${RUN_CWD:-$T/work}" && printf '%s' "$payload" \
    | env -i PATH="$PATH" HOME="$T/home" "$@" bash "$HERE/vue_style_guard.sh" 2>&1)
  if grep -q '"deny"' <<< "$OUT"; then got=deny; else got=pass; fi
  if [ "$got" = "$want" ]; then ok "$label"; else ko "$label (wanted $want, got $got) :: ${OUT:0:140}"; fi
}
write_p() { jq -cn --arg fp "$1" --arg c "$2" '{tool_name:"Write",tool_input:{file_path:$fp,content:$c}}'; }
edit_p()  { jq -cn --arg fp "$1" --arg n "$2" '{tool_name:"Edit",tool_input:{file_path:$fp,old_string:"x",new_string:$n}}'; }
multi_p() { jq -cn --arg fp "$1" --arg a "$2" --arg b "$3" '{tool_name:"MultiEdit",tool_input:{file_path:$fp,edits:[{old_string:"x",new_string:$a},{old_string:"y",new_string:$b}]}}'; }

R="$T/work/app"; mkdir -p "$R"
V="$R/Component.vue"
CLEAN=$'<template><div class="a"/></template>\n<script>export default {}</script>\n'

echo "Write"
vue "denies a <style> block" deny "$(write_p "$V" $'<template><div/></template>\n<style>.a{color:red}</style>\n')" "VUE_STYLE_GUARD_ROOTS=$R"
grep -q '<style> block detected' <<< "$OUT" && ok "message names the <style> block" || ko "message lacks the <style> block :: ${OUT:0:200}"
vue "denies <style scoped>" deny "$(write_p "$V" $'<template/>\n<style scoped lang="scss">\n.a{}\n</style>\n')" "VUE_STYLE_GUARD_ROOTS=$R"
vue "denies an upper-case <STYLE> block" deny "$(write_p "$V" $'<STYLE>.a{}</STYLE>\n')" "VUE_STYLE_GUARD_ROOTS=$R"
vue "denies a static style attribute" deny "$(write_p "$V" '<template><div style="color:red"/></template>')" "VUE_STYLE_GUARD_ROOTS=$R"
grep -q 'style attribute detected' <<< "$OUT" && ok "message names the style attribute" || ko "message lacks the style attribute :: ${OUT:0:200}"
vue "denies a :style binding" deny "$(write_p "$V" '<template><div :style="{ color: c }"/></template>')" "VUE_STYLE_GUARD_ROOTS=$R"
vue "denies a v-bind:style binding" deny "$(write_p "$V" "<template><div v-bind:style='s'/></template>")" "VUE_STYLE_GUARD_ROOTS=$R"
vue "denies a style attribute with spaces around =" deny "$(write_p "$V" '<template><div style = "color:red"/></template>')" "VUE_STYLE_GUARD_ROOTS=$R"
vue "accepts a component without CSS" pass "$(write_p "$V" "$CLEAN")" "VUE_STYLE_GUARD_ROOTS=$R"
vue "accepts font-style= (a different attribute)" pass "$(write_p "$V" '<template><text font-style="italic"/></template>')" "VUE_STYLE_GUARD_ROOTS=$R"
vue "accepts the word style in text and script" pass "$(write_p "$V" $'<template><p>the style of it</p></template>\n<script>const styles = 1</script>\n')" "VUE_STYLE_GUARD_ROOTS=$R"

echo "Edit and MultiEdit"
vue "denies an Edit that introduces a <style> block" deny "$(edit_p "$V" '<style>.a{}</style>')" "VUE_STYLE_GUARD_ROOTS=$R"
vue "denies an Edit that introduces a style attribute" deny "$(edit_p "$V" '<div style="x">')" "VUE_STYLE_GUARD_ROOTS=$R"
vue "accepts an Edit without CSS" pass "$(edit_p "$V" '<div class="b">')" "VUE_STYLE_GUARD_ROOTS=$R"
vue "denies a MultiEdit whose second edit introduces CSS" deny "$(multi_p "$V" '<div class="b">' '<p :style="s">')" "VUE_STYLE_GUARD_ROOTS=$R"
vue "accepts a MultiEdit without CSS" pass "$(multi_p "$V" '<div class="b">' '<p class="c">')" "VUE_STYLE_GUARD_ROOTS=$R"
printf '<template/>\n<style>.old{}</style>\n' > "$V"
vue "judges the introduced text, not the CSS already on disk" pass "$(edit_p "$V" '<div class="b">')" "VUE_STYLE_GUARD_ROOTS=$R"

echo "scope"
vue "ignores a .vue file outside the roots" pass "$(write_p "$T/work/elsewhere/C.vue" '<style>.a{}</style>')" "VUE_STYLE_GUARD_ROOTS=$R"
mkdir -p "$R-other"
vue "ignores a sibling directory sharing the root's prefix" pass "$(write_p "$R-other/C.vue" '<style>.a{}</style>')" "VUE_STYLE_GUARD_ROOTS=$R"
vue "ignores a file that is not .vue" pass "$(write_p "$R/styles.css" '<style>.a{}</style>')" "VUE_STYLE_GUARD_ROOTS=$R"
vue "ignores other tools" pass '{"tool_name":"Read","tool_input":{"file_path":"'"$V"'"}}' "VUE_STYLE_GUARD_ROOTS=$R"
vue "ignores a payload without file_path" pass '{"tool_name":"Write","tool_input":{"content":"<style>"}}' "VUE_STYLE_GUARD_ROOTS=$R"
vue "covers the second root of a list" deny "$(write_p "$V" '<style>.a{}</style>')" "VUE_STYLE_GUARD_ROOTS=$T/work/elsewhere $R"
vue "accepts a root written with a trailing slash" deny "$(write_p "$V" '<style>.a{}</style>')" "VUE_STYLE_GUARD_ROOTS=$R/"
RUN_CWD=$R vue "default scope: the current directory when nothing is set" deny "$(write_p "$V" '<style>.a{}</style>')"
vue "default scope: CLAUDE_PROJECT_DIR when VUE_STYLE_GUARD_ROOTS is unset" deny "$(write_p "$V" '<style>.a{}</style>')" "CLAUDE_PROJECT_DIR=$R"

echo "Result: $PASS OK, $FAIL failure(s)"
[ "$FAIL" -eq 0 ]
