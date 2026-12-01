# direct-access-guard

## Problem

In a legacy PHP application, include and class files are not meant to be requested
directly by URL: each one opens with a guard line (`die`, `exit`, a `defined()` test...)
that stops a direct hit. A model that creates a new include file forgets the guard, and
the file then runs on its own when someone requests its URL.

## What it does

`direct_access_guard.sh` is a `PostToolUse` hook on `Write`. For a file under the roots
whose path matches one of the globs, it looks for the guard pattern in the first lines of
the file just written. When it is missing it exits 2, and the message (with your guard
example, if you set one) is fed back to Claude so it adds the line.

The default scope is the suffixes `*.inc.php *.class.php`. That choice came from
measuring an existing codebase: 94% of its include files and 96% of its class files
carried the guard, while front controllers, namespaced modern code, CLI scripts and
vendored code never use it and must not be flagged. Restricting the hook to the
include/class suffixes keeps it silent on all of those. Calibrate your own globs the same
way (count the guarded files per suffix) before you trust the hook.

## Install

```bash
mkdir -p ~/.claude/hooks
cp hooks/direct-access-guard/direct_access_guard.sh ~/.claude/hooks/
```

Then merge `settings.snippet.json` into `~/.claude/settings.json`: append its
`PostToolUse` entry to your `hooks.PostToolUse` array. Requires `jq`.

Hooks inherit the `env` block of `settings.json`, where you override the variables below.

## Configuration

| Variable | Default | Meaning |
|---|---|---|
| `DIRECT_ACCESS_ROOTS` | `$CLAUDE_PROJECT_DIR`, else the current directory | Space-separated directories the rule applies to. |
| `DIRECT_ACCESS_FILES` | `*.inc.php *.class.php` | Space-separated shell globs matched against the full path (`*/lib/*.php`). |
| `DIRECT_ACCESS_PATTERN` | `(^\|[^[:alnum:]_])(die\|exit)[[:space:]]*[(;]` | Extended regular expression (`grep -E`) that must match one of the first lines. The default accepts any `die(` / `exit;` near the top: loose on purpose, tighten it to your own guard. |
| `DIRECT_ACCESS_LINES` | `20` | The guard is looked for in this many first lines. |
| `DIRECT_ACCESS_HINT` | empty | Guard example shown to Claude in the message. |

### Example: a `REQUEST_URI` guard

```json
{
  "env": {
    "DIRECT_ACCESS_PATTERN": "stristr\\(\\$_SERVER\\['REQUEST_URI'\\]",
    "DIRECT_ACCESS_HINT": "if (stristr($_SERVER['REQUEST_URI'], \"<file name>\")) die(\"no access\");"
  }
}
```

With it, a new include file must open with
`if (stristr($_SERVER['REQUEST_URI'], "file.inc.php")) die("no access");`; a bare
`die()` or a `defined()` guard is refused.

## Test

```bash
bash hooks/direct-access-guard/test.sh
```

Writes files in a throwaway directory and plays `PostToolUse` payloads: missing guard,
accepted guards, guard below the window, suffix not listed, outside the roots, custom
globs, the `REQUEST_URI` configuration above as written, an invalid pattern.

## Threat model & limits

- `PostToolUse` means the file already exists when the hook speaks: exit 2 asks Claude
  to fix it, nothing is reverted.
- Wired on `Write` only: an `Edit` that removes the guard from an existing file is not
  caught. A rewrite with `Write` is checked like a creation.
- It looks at the first lines for a pattern, not at what the guard does. A commented-out
  guard that still matches the pattern passes.
- An invalid `DIRECT_ACCESS_PATTERN` makes `grep` fail, so every matching file is flagged,
  loudly, rather than letting everything through.

## Pairs with

- [`license-guard`](../license-guard/): the same "check new files at creation" idea, for
  the license header.
- [`syntax-gate`](../syntax-gate/): `php -l` on the same `Write`.
