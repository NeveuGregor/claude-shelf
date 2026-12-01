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
# PreToolUse Bash + MCP browser tools: refuses to drive a browser to a host that is not
# on the allow-list (default: the local machine only).
#
# A browser harness can guard itself, but it is not the only road to a browser: MCP
# browser tools (Playwright, Chrome DevTools…) are another, and they do not go through
# it. So this guard lives in the hook layer, where every road passes.
#
# What is at stake: the people who run Claude Code often have legitimate access to
# customer or production instances. An agent browsing and clicking around in one of
# them is an incident, not a slip.

BROWSE_GUARD_ALLOWED_HOSTS="${BROWSE_GUARD_ALLOWED_HOSTS:-localhost 127.0.0.1 ::1 [::1]}"

INPUT=$(cat)
TOOL=$(jq -r '.tool_name // empty' <<< "$INPUT")

deny() {
  printf '%s\n' "$1" >&2
  exit 2
}

# A host is accepted if it is listed in BROWSE_GUARD_ALLOWED_HOSTS.
host_allowed() {
  local h="$1" a
  for a in $BROWSE_GUARD_ALLOWED_HOSTS; do
    [ "$h" = "$a" ] && return 0
  done
  return 1
}

# Extracts the host of an absolute http(s) URL the way a browser reads it: missing or
# extra slashes (http:host, http:///host), credentials (user:pass@) stripped, IPv6 kept
# in brackets. An authority holding a backslash is returned as is, hence refused:
# "\" means "/" to a browser, but escapes a character in JS code (\x40 = @), and
# neither reading holds for the other.
host_of() {
  local a="${1#*:}"
  while [ "${a:0:1}" = / ]; do a="${a:1}"; done
  a="${a%%[/?#]*}"
  case "$a" in *\\*) printf '%s' "$a"; return ;; esac
  a="${a##*@}"
  case "$a" in
    \[*\]*) a="${a%%]*}]" ;;
    *) a="${a%%:*}" ;;
  esac
  printf '%s' "$a"
}

# Callers only pass absolute URLs: an empty host is not a relative URL, it is a URL
# this guard cannot read, hence refused.
check_url() {
  local url="$1" h
  [ -n "$url" ] || return 0
  h=$(host_of "$url")
  if ! host_allowed "$h"; then
    deny "Navigation refused to \`${h:-$url}\`: this guard only allows $BROWSE_GUARD_ALLOWED_HOSTS.
A browser is only driven against a local development instance.
If this target really is a development instance, add its host to BROWSE_GUARD_ALLOWED_HOSTS in the env block of ~/.claude/settings.json."
  fi
}

case "$TOOL" in
  # Browser tools exposed by MCP. The exact name depends on the server installed
  # (@playwright/mcp exposes mcp__playwright__browser_navigate, chrome-devtools-mcp
  # mcp__chrome-devtools__navigate_page): filtered on the pattern rather than a fixed
  # list, so a server with a different name does not slip through. *chrome* mirrors the
  # settings.json matcher: *chrome_devtools* let the dash of chrome-devtools through.
  *[Bb]rowser*|*playwright*|*puppeteer*|*chrome*)
    # Every string of tool_input that looks like an absolute URL is checked: depending
    # on the tool the parameter is url, urls[], link… Tabs and newlines are removed
    # first, as the browser does: otherwise "http://localhost⏎:x@customer" reads as two
    # pieces, the first of which is local.
    while IFS= read -r U; do
      check_url "$U"
    done < <(jq -r '.tool_input | .. | strings | gsub("[\t\r\n]"; "")' <<< "$INPUT" 2>/dev/null \
             | grep -oiE '\bhttps?:[^"'"'"' ]+' || true)
    ;;

  Bash)
    CMD=$(jq -r '.tool_input.command // empty' <<< "$INPUT")
    # Only commands that actually drive a browser are judged. Filtering everything that
    # holds a URL would turn this guard into a general network ban, which is not its
    # job (curl, git, npm stay free). web-browse is the folder of the web-browse skill's
    # harness, named even by a `cd web-browse && node …`.
    if grep -qE 'playwright|puppeteer|web-browse|chromedriver|selenium' <<< "$CMD"; then
      # A package install MENTIONS playwright, it does not drive it: its URLs are
      # registries, not navigation targets. Without this exclusion the guard refused
      # `npm i playwright-core --registry https://registry.npmjs.org`, the very command
      # the harness install needs. Only the install segment is set aside: the command
      # is cut at shell operators, otherwise "npm i x && node drive.js https://customer"
      # went through whole. The operator becomes a space; the newline is removed, since
      # it can split a URL, as in the MCP tools.
      while IFS= read -r U; do
        check_url "$U"
      done < <(sed -E 's/[;&|()`]/\n /g' <<< "$CMD" \
               | grep -vE '^[[:space:]]*(npm|yarn|pnpm)[[:space:]]+(i|install|add|ci)([[:space:]]|$)' \
               | tr -d '\t\r\n' | grep -oiE '\bhttps?:[^"'"'"' ]+' || true)
    fi
    ;;
esac

exit 0
