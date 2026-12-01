# syntax-gate

## Problem

"Check the syntax before you conclude" in a `CLAUDE.md` is an instruction the model
follows when it remembers. A broken file that reaches the end of the turn costs you a
round trip.

## What it does

`syntax_gate.sh` is a `PostToolUse` hook on `Edit`, `Write` and `MultiEdit`. It checks
the file just written by extension and, on a syntax error, exits 2 with the checker's
output so Claude fixes it at once:

| Extension | Checker |
|---|---|
| `php` | `php -l` |
| `js`, `mjs`, `cjs` | `node --check` |
| `py` | `ast.parse` through `python3` (no `__pycache__` written) |
| `sh`, `bash` | `bash -n` |
| `json` | `jq empty` |
| `xml` | `xmllint --noout` |

A checker that is not installed is skipped silently, never reported as a syntax error.
Other extensions (`ts`, `tsx`, `vue`, `rs`...) are not covered on purpose: without the
project's own configuration a linter produces noise, not a verdict. The cost becomes
constant and out of the model's control.

## Install

```bash
mkdir -p ~/.claude/hooks
cp hooks/syntax-gate/syntax_gate.sh ~/.claude/hooks/
```

Then merge `settings.snippet.json` into `~/.claude/settings.json`: append its
`PostToolUse` entry to your `hooks.PostToolUse` array. Requires `jq`; the checkers you
want to benefit from (`php`, `node`, `python3`, `xmllint`) must be on `PATH`.

Hooks inherit the `env` block of `settings.json`, where you override the variable below.

## Configuration

| Variable | Default | Meaning |
|---|---|---|
| `SYNTAX_GATE_EXCLUDE_ROOTS` | empty | Space-separated directories skipped by the gate, for example a tree already covered by a heavier quality gate, so it is not linted twice. |

There is no scope to configure: by default the gate runs on every file Claude writes,
anywhere, so it cannot go dead on a wrong path.

## Test

```bash
bash hooks/syntax-gate/test.sh
```

A broken and a valid file per language, the extensions it ignores, the exclusion roots,
and a `PATH` without the checkers to prove they are skipped without a false alarm. A
language whose checker is missing on the machine running the test is reported as skipped.

## Threat model & limits

- Syntax only: no type check, no lint, no semantic analysis. `php -l` uses the `php` on
  `PATH`, so it checks against that version only.
- `PostToolUse` means the file is already written; exit 2 tells Claude, nothing is
  reverted. In the middle of a multi-file refactor an intermediate file may legitimately
  not parse: the gate will say so on each edit until the last one lands.
- A write through Bash is not seen.
- `python3` reads the file as UTF-8: a Python file in another encoding is reported as
  broken.

## Pairs with

- [`vue-style-guard`](../vue-style-guard/), [`license-guard`](../license-guard/) and
  [`direct-access-guard`](../direct-access-guard/): other cheap, deterministic checks on
  the same writes.
- [`iso-guards`](../iso-guards/): the encoding side of the same legacy-PHP workflow.
