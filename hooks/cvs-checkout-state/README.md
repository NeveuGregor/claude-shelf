# cvs-checkout-state

## Problem

When CVS is driven from an IDE and Claude only reads it, Claude starts each session
blind to your uncommitted work: it can overwrite a file you modified, restore one you
removed, or edit through a conflict. It cannot just ask CVS: `cvs update` (even `cvs -qn
update`, ~23 s on a large tree) is slow or forbidden.

## What it does

`cvs_checkout_state.sh` is a `SessionStart` hook (`startup`, `clear`, `compact`). It reads
every `CVS/Entries` file under the roots, with no `cvs` command, and injects the local
state into the session context, plus a one-line summary in the transcript. Entry by
entry:

| Verdict | Entry |
|---|---|
| `added` | revision `0` |
| `removed` | negative revision (`-1.4`) |
| `deleted` | listed in `Entries` but missing on disk |
| `conflict` | `Result of merge+<date>` and the file still has that date (as CVS judges it) |
| `modified` | `Result of merge` without date, a conflict file touched since, or a file whose date differs from the recorded one |

Only the date counts: a `touch`, or a copy without `-p`, counts as a modification. The
context tells Claude that such files are uncommitted work in progress, not to overwrite
or restore them without your agreement, and that a conflict is yours to resolve first.
The list is capped at 20 (conflicts first); the counts stay exact. A clean checkout, or a
directory that is not a CVS checkout, injects nothing.

## Install

```bash
mkdir -p ~/.claude/hooks
cp hooks/cvs-checkout-state/cvs_checkout_state.sh ~/.claude/hooks/
```

Then merge `settings.snippet.json` into `~/.claude/settings.json`: append its
`SessionStart` entry to your `hooks.SessionStart` array. Requires `jq` and `perl` (one
Perl process stats the whole tree: 1 to 3 s for ~35,000 files on a cold cache, hence the
30 s timeout in the snippet).

Hooks inherit the `env` block of `settings.json`, where you override the variables below.

## Configuration

| Variable | Default | Meaning |
|---|---|---|
| `CVS_STATE_ROOTS` | `$CLAUDE_PROJECT_DIR`, else the current directory | Space-separated directories searched for `CVS/Entries` files (`.git` and `node_modules` pruned). Trailing slashes and symbolic links are fine; a missing directory is skipped. |
| `CVS_STATE_IGNORE` | empty | Perl regular expression matched against each file's full path; matching files are left out (generated files rewritten by a local build, for example `/dist/.*\.js$`). |

Scope is auto-detected: the hook looks for `CVS/Entries` below the roots, so the default
(the project) is live on any project and silent where there is no CVS. There is no
"wrong path" state to go dead on, except a `CVS_STATE_ROOTS` you set yourself to a
directory that does not exist (skipped without a message).

## Test

```bash
bash hooks/cvs-checkout-state/test.sh
```

Builds a fake checkout with one `CVS/Entries` line per case (dates written literally in
the CVS format and set with `touch` in UTC, so the test does not depend on the day or the
time zone) and checks each verdict, the roots handling, the ignore regex and the cap.

## Threat model & limits

- Information only: it blocks nothing and runs no command that writes.
- It sees the local side only. Files that are behind the server do not appear; run
  `cvs -qn update` yourself for that.
- The verdict rests on file dates against `CVS/Entries`, not on content: a file touched
  without change shows as `modified`; a file modified within the same second as the
  recorded date does not.
- The injected text comes from file names in your tree: a file named like an instruction
  reaches Claude's context. Treat the tree as trusted.

## Pairs with

- [`cvs-guard`](../cvs-guard/): refuses every CVS write from Claude; this hook is its
  read-only complement.
- [`iso-guards`](../iso-guards/): `iso_stop.sh` uses the same `CVS/Entries` dates to skip
  files that just came out of an update.
