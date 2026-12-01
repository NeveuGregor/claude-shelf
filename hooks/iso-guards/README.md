# iso-guards

## Problem

A legacy codebase stored in ISO-8859-1 (typical of old PHP projects) does not survive a
UTF-8 toolchain. `Read` shows the accents of such a file as U+FFFD; copied back into an
edit they are lost, and an `Edit` on a non-ASCII ISO file used to replace the bytes with
U+FFFD silently (a real incident: whole files corrupted in two release-branch
checkouts). On top of that, a file Claude creates is UTF-8 and stays so in a tree that is
otherwise ISO-8859-1, and writes made through Bash (`sed -i`, a redirection, a
conversion script) never pass through the tool hooks.

## What it does

Four hooks, one family:

| Script | Event | What it does |
|---|---|---|
| `iso_pre.sh` | `PreToolUse` Edit / Write / MultiEdit | Denies a write whose text holds more U+FFFD than the text it replaces (Edit) or the current file (Write); denies an `old_string` with U+FFFD that is absent from the file (Edit would find nothing); denies an edit of an existing ISO-8859-1 file with non-ASCII bytes. A U+FFFD already in the file may be kept. |
| `iso_post.sh` | `PostToolUse` Edit / Write / MultiEdit | Safety net: if the file written now contains U+FFFD, exits 2 and tells Claude to stop and warn you. |
| `iso_stop.sh` | `Stop` | Scans the files modified since the previous Stop, whatever the tool (Bash writes included), for U+FFFD and for mixed encoding (UTF-8 sequences in a file that is not UTF-8). Exits 2 with the list. |
| `new_file_encoding.sh` | `PostToolUse` Write | Converts a file that `Write` has just created to ISO-8859-1 (`.php`, or a `.xml` whose first line declares `iso-8859-1`). A character with no ISO-8859-1 equivalent is transliterated by `iconv` (an em dash becomes `--`, the euro sign `EUR`) and exit 2 lists the lines so Claude can fix them. Modification time preserved. Idea and first version by Quentin (@dev-quentin). |

Details worth knowing:

- `iso_stop.sh` skips a file whose date is still the one recorded in `CVS/Entries` (it
  comes straight from an update) and, for a U+FFFD found in a CVS-tracked file, runs
  `cvs diff -N` (read-only) to tell a U+FFFD added this turn from one already in the
  revision. Outside CVS neither rule applies.
- `iso_stop.sh` keeps a marker at `${TMPDIR:-/tmp}/claude-iso-stop-<session>`, touched at
  every Stop. Its `stop_hook_active` guard prevents a loop on the continuation it
  triggers.
- `iso_pre.sh` and `iso_post.sh` also watch the working-copy directory of the `iso-edit`
  skill, whose copies are UTF-8 on purpose.

## Install

```bash
mkdir -p ~/.claude/hooks
cp hooks/iso-guards/{iso_pre,iso_post,iso_stop,new_file_encoding}.sh ~/.claude/hooks/
```

Then merge `settings.snippet.json` into `~/.claude/settings.json`: append each entry to
the matching `hooks.<Event>` array. Requires `jq`, `iconv` and `file`
(and `cvs`, optionally, for `iso_stop.sh`). `rtk` is used when present, plain commands
otherwise.

Hooks inherit the `env` block of `settings.json`, which is where you override the
variables below:

```json
{ "env": { "ISO_GUARD_ROOTS": "/path/to/legacy-checkout /path/to/other-branch" } }
```

**Wire the hooks where they apply.** With no `ISO_GUARD_ROOTS`, the scope is the current
project. `new_file_encoding.sh` converts new `.php` files to ISO-8859-1 there: wired at
user level without `ISO_GUARD_ROOTS`, it would do so in your UTF-8 projects too. Put the
snippet in the legacy project's `.claude/settings.json`, or set `ISO_GUARD_ROOTS`.

## Configuration

| Variable | Default | Meaning |
|---|---|---|
| `ISO_GUARD_ROOTS` | `$CLAUDE_PROJECT_DIR`, else the current directory | Space-separated directories the guards watch: the main checkout and, say, frozen release branches. Paths with spaces are not supported. A root that does not exist is skipped. |
| `ISO_GUARD_EXCLUDE` | empty | Space-separated shell globs matched against the full path (`*/dist/*.js */vendor/*`). Matching files skip the U+FFFD checks (bundles that legitimately contain it). The ISO-8859-1 check of `iso_pre.sh` still applies. |
| `ISO_GUARD_NEW_EXT` | `php` | Space-separated extensions that `new_file_encoding.sh` converts to ISO-8859-1. A `.xml` that declares `iso-8859-1` is always converted. |
| `ISO_GUARD_EDIT_DIR` | `/tmp/iso-edit` | Working-copy directory of the `iso-edit` skill, watched by `iso_pre.sh` and `iso_post.sh`. |
| `CANARY_HANDOFF_DIR` | `$HOME/.local/state/claude-canary` | `iso_stop.sh` only. Where the optional canary hook leaves `.key-<session>`: the first Stop of a session starts from that file's date, otherwise from one hour ago. |

The scope defaults to something live (the project), so the guards are never dead on an
empty path. To prove they are live on your setup, ask Claude to write a file containing
U+FFFD under a root: `iso_pre.sh` must refuse it.

## Test

```bash
bash hooks/iso-guards/test.sh
```

Runs the four hooks on forged payloads in a throwaway directory, with a clean
environment: every deny path, plus the legitimate cases that must pass (fixtures are
built byte for byte). The real-CVS cases need `cvs` and are skipped without it.

## Threat model & limits

- These are guardrails against a model mistake, not a security boundary: the pre/post
  hooks read `tool_input.file_path` and the text fields only.
- Writes made through Bash are caught at the next Stop, after the fact: `iso_stop.sh`
  reports, it cannot prevent.
- `iso_pre.sh` reads `new_string` / `content`: for `MultiEdit` only the ISO-file check
  applies. `NotebookEdit` is not covered.
- Encoding detection relies on `file --mime-encoding` (`iso-8859-1`, `iso-8859-15`,
  `unknown-8bit`); a file that is valid UTF-8 or ASCII is never touched.
- `iso_stop.sh` looks at `*.php *.js *.xml *.html *.tpl *.css *.txt` and prunes `CVS`,
  `.git`, `vendor`, `node_modules` and `.claude`. "Modified this turn" means newer than
  the marker: a clock jump or a file copied with `cp -p` can fool it. The scan is a
  `find` over the roots at every Stop: on a very large tree, narrow `ISO_GUARD_ROOTS`.
- Observed on Claude Code 2.1.316: `Edit` and `Write` refuse a non-UTF-8 file themselves,
  before user `PreToolUse` hooks run, so the ISO-file deny of `iso_pre.sh` no longer fires
  there. It stays for sessions where the encodings mod is not loaded.

## Pairs with

- [`mods/encodings`](../../mods/encodings/): converts ISO-8859-1 files to UTF-8 for the
  duration of `Edit` / `Write` / `Read` and back, byte for byte. These hooks cover what
  the mod does not: new files, U+FFFD in the written text, Bash writes.
- The `iso-edit` skill (published separately): the safe edit path that the deny messages
  point to when the mod is not loaded.
- [`canary`](../canary/): optional, for the Stop marker start (see `CANARY_HANDOFF_DIR`).
- [`cvs-checkout-state`](../cvs-checkout-state/): the same CVS-checkout world, read from
  `CVS/Entries`.
