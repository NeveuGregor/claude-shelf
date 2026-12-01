# browse-guard

## Problem

Give Claude a browser (Playwright MCP, Chrome DevTools MCP, a script driving a headless
browser) and it can reach any site you can. The people who run Claude Code often have
legitimate access to customer or production instances, logged in with real accounts.
An agent browsing and clicking around in one of them — submitting a form, deleting a
record while "reproducing a bug" — is an incident, not a slip.

## What it does

`browse_guard.sh` is a `PreToolUse` hook on `Bash` and on MCP browser tools. It refuses
(exit 2) any navigation to a host that is not in `BROWSE_GUARD_ALLOWED_HOSTS`, by
default the local machine only.

- **MCP browser tools** (tool name containing `browser`, `Browser`, `playwright`,
  `puppeteer` or `chrome`): *every* string of `tool_input` is scanned for absolute
  URLs, not just a `url` field, because some tools navigate by running code
  (`browser_evaluate`, `browser_run_code_unsafe`).
- **Bash**: only commands that actually drive a browser are judged — those mentioning
  `playwright`, `puppeteer`, `chromedriver`, `selenium`, or the `web-browse` harness
  folder.
  `curl`, `git`, `npm` stay free: this is not a network ban. A package install segment
  (`npm|yarn|pnpm i|install|add|ci`) is set aside, since its URLs are registries, but
  only that segment: `npm i x && node drive.js https://remote` is still refused.
- The host is read the way a browser reads it: credentials stripped
  (`http://localhost:x@remote` is `remote`), extra or missing slashes
  (`http:///remote`, `http:remote`), IPv6 in brackets, tabs and newlines removed before
  parsing. An authority holding a backslash is refused outright: a browser reads `\` as
  `/`, JS code reads it as an escape (`\x40` is `@`), and neither reading is safe for the
  other.

**Scope:** global and live by default. The allow-list defaults to
`localhost 127.0.0.1 ::1 [::1]`; there is no path to get wrong.

## Install

```bash
cp hooks/browse-guard/browse_guard.sh ~/.claude/hooks/
```

Then append the `PreToolUse` entry of `settings.snippet.json` to `hooks.PreToolUse` in
`~/.claude/settings.json`. Requires `jq`.

## Configuration

Set variables in the `env` block of `~/.claude/settings.json`.

| Variable | Default | Meaning |
|---|---|---|
| `BROWSE_GUARD_ALLOWED_HOSTS` | `localhost 127.0.0.1 ::1 [::1]` | Space-separated hosts a browser may be driven to. **Security**: each host added can be browsed and clicked by the agent. Add development instances only, knowingly, never "to try". |

## Test

```bash
bash hooks/browse-guard/test.sh
```

## Threat model & limits

- The hook filters text. It stops a model mistake, not a deliberate bypass: a URL
  assembled at run time (`"https://" + host`), read from a file or a variable, or a
  driver script whose name matches none of the Bash keywords (e.g. the harness run as
  `node session.cjs …` from a directory entered by an earlier command).
- MCP tool names are matched on the substrings above; a browser server named otherwise
  needs its own entry in the matcher and in the `case` of the script.
- The match is broad on purpose: once installed, *every* browser tool whose name holds
  `chrome` or `browser` — Claude in Chrome (`mcp__claude-in-chrome__*`) and the built-in
  browser (`mcp__Claude_Browser__*`) included — can only reach the allowed hosts. If
  you use them for ordinary web browsing, narrow the matcher and the `case`, knowingly.
- A click on a link, or a redirect, that leads to a remote host is not seen: the guard
  checks the URLs the agent passes, not where a page takes it afterwards.
- It never returns `allow`: when nothing matches, the normal permission flow applies.

## Pairs with

- The `web-browse` skill: its harness only targets local instances, and this guard
  enforces the same rule on every other road to a browser.
