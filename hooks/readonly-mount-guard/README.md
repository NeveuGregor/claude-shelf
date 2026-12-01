# readonly-mount-guard

## Problem

On many dev machines the web server serves a *view* of your checkout: an overlay, a
bind mount or a sync target under its document root. Claude finds files there (stack
traces, logs and URLs point at it) and edits them in place. The change never reaches
the checkout: it is lost at the next remount, or silently diverges from what you
commit. That happened for real, which is why this guard exists.

## What it does

`readonly_mount_guard.sh` is a `PreToolUse` hook on `Edit|Write|MultiEdit|NotebookEdit|Bash`.

- **Edit tools**: any `file_path` (or `notebook_path`) under `READONLY_MOUNT_ROOT` is
  refused (exit 2). When `READONLY_MOUNT_MAP` maps that part of the mount to a
  checkout, the refusal gives the exact path to edit instead.
- **Bash**: a command that names the mount root is split into segments (outside quotes,
  on `;`, `&&`, `||`, `|`, `&`, newlines). Each segment that names the mount, or that
  receives through a pipe the output of such a segment, must start with an
  allow-listed read verb (`ls`, `cat`, `head`, `tail`, `grep`, `rg`, `find`, `stat`,
  `wc`, `diff`, `du`, `findmnt`…), and a piped segment may only filter (`sort`, `uniq`,
  `cut`, `jq`…). Refused as well:
  - a redirection *to* the mount (`> <mount>/x`, `>| <mount>/x`), whatever the verb;
  - `find -delete/-exec/-ok/-fprint…`, `rg --pre`, `tree -o/-R`, which write or execute;
  - `cd <mount>`: tolerating it would let the following segments act without naming
    the path;
  - a quote left open (the split is not reliable);
  - a command substitution that writes, judged both as a whole (`rm $(find <mount>)`)
    and from the inside (`ls $(rm <mount>/x)`).
- Plain reads pass, error redirections included (`ls <mount> 2>/dev/null`), and
  commands that never name the mount are not looked at.

**Scope:** live by default. `READONLY_MOUNT_ROOT` defaults to `/var/www/html`, the
usual document root; if your web server serves another directory, set it, or the guard
protects a directory you do not use.

## Install

```bash
cp hooks/readonly-mount-guard/readonly_mount_guard.sh ~/.claude/hooks/
```

Then append the `PreToolUse` entry of `settings.snippet.json` to `hooks.PreToolUse` in
`~/.claude/settings.json`. Requires `jq`, `awk`, `sed`.

## Configuration

Set variables in the `env` block of `~/.claude/settings.json`.

| Variable | Default | Meaning |
|---|---|---|
| `READONLY_MOUNT_ROOT` | `/var/www/html` | The mounted view where nothing must be changed. Absolute path, trailing slash optional. |
| `READONLY_MOUNT_MAP` | empty | Space-separated `mount=checkout` pairs, used to suggest the path to edit, e.g. `/var/www/html/app=$HOME/src/app`. Without a matching pair the refusal still happens, with no suggestion. |

## Test

```bash
bash hooks/readonly-mount-guard/test.sh
```

## Threat model & limits

- The hook filters the command text. It stops a model mistake, not a deliberate bypass:
  a path built in a variable, a relative path from a directory reached without `cd`
  (e.g. `pushd`), a script file that writes there.
- Use absolute paths when reading the mount: since `cd <mount>` is refused, the
  allow-listed reads must name it in full.
- The Bash check works on segments, not on a full shell parser. When in doubt it
  refuses; it never returns `allow`.

## Pairs with

- [`git-guard`](../git-guard/) and [`cvs-guard`](../cvs-guard/), when the mounted view is
  a CVS checkout served by the web server.
