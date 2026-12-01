# license-guard

## Problem

Every source file of a project should open with the same license header, and a model
that creates files forgets it. Reviewing for it afterwards is tedious; refusing the file
at creation time costs nothing.

## What it does

`license_guard.sh` is a `PreToolUse` hook on `Write`. For a file under the roots whose
extension is in the list, it looks for the required pattern in the first lines of the
content and denies the write, with a message that quotes the pattern (and your header
example, if you set one), when it is missing.

- `Write` only: file creation and full rewrites (a rewrite that drops the header is
  caught). `Edit` is deliberately not checked: legacy files without a header would raise
  noise on every fix. To extend the rule to `Edit`, first check that all existing code
  already carries the header.
- Adapted from a `license_lint.sh` hook by Quentin (@dev-quentin).

## Install

```bash
mkdir -p ~/.claude/hooks
cp hooks/license-guard/license_guard.sh ~/.claude/hooks/
```

Then merge `settings.snippet.json` into `~/.claude/settings.json`: append its
`PreToolUse` entry to your `hooks.PreToolUse` array. Requires `jq`. Wired at user level
it also fires when the session is launched outside the project, which a project-level
hook does not; set `LICENSE_GUARD_ROOTS` so it applies to the right trees only.

Hooks inherit the `env` block of `settings.json`, where you override the variables below.

## Configuration

| Variable | Default | Meaning |
|---|---|---|
| `LICENSE_GUARD_ROOTS` | `$CLAUDE_PROJECT_DIR`, else the current directory | Space-separated directories the rule applies to. Files elsewhere pass. |
| `LICENSE_GUARD_EXT` | `php js ts vue py sh` | Space-separated extensions that need a header (no dot). |
| `LICENSE_GUARD_PATTERN` | `SPDX-License-Identifier\|@license\|[Cc]opyright` | One extended regular expression (`grep -E`, case sensitive) that must match a line of the header. |
| `LICENSE_GUARD_LINES` | `30` | The header is looked for in this many first lines of the content. |
| `LICENSE_GUARD_HINT` | empty | Header example shown to Claude in the deny message, so it can write the right one at once. Shown for every extension: keep it language-neutral, or restrict `LICENSE_GUARD_EXT` to one language family. |

### Example: CeCILL-style header

```json
{
  "env": {
    "LICENSE_GUARD_EXT": "php js ts",
    "LICENSE_GUARD_PATTERN": "@license[[:space:]]+CeCILL-B",
    "LICENSE_GUARD_HINT": "/**\n * @author    Your Name <you@example.org>\n * @copyright 2026 Your Name\n * @license   CeCILL-B Free Software License Agreement\n */"
  }
}
```

A new `.php` file must then carry an `@license CeCILL-B` line in its first 30 lines (after
the `<?php` tag, for instance); a file with only an SPDX line, or another license, is
refused.

## Test

```bash
bash hooks/license-guard/test.sh
```

Forged `Write` payloads in a throwaway directory: missing, accepted, buried too deep,
wrong license, outside the roots, wrong extension, `Edit` ignored, default scopes. The
CeCILL-style configuration above is tested as written.

## Threat model & limits

- It checks the text of the `Write` payload, not the file after the fact, and only for
  the extensions and roots you list: a guardrail against forgetting, not a legal control.
- One regular expression: it cannot require two independent lines. Use alternation or a
  stricter single pattern.
- An invalid `LICENSE_GUARD_PATTERN` makes `grep` fail, so every `Write` is denied, loudly,
  with the pattern in the message, rather than letting everything through.
- `Edit` and `MultiEdit` are not checked (see above).

## Pairs with

- [`new-project`](../../skills/new-project/): creates the project's license and the
  header that this hook then enforces on new files.
- [`direct-access-guard`](../direct-access-guard/): the same "check new files at creation"
  idea, for the guard line of PHP include files.
