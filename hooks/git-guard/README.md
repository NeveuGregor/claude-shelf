# git-guard

## Problem

A tree versioned with CVS sometimes sits inside, or next to, a git repository, and an
agent used to git reaches for `git commit` or `git push` out of habit. That records or
publishes code that belongs to another version control system. A global deny rule
(`Bash(git commit *)`) is no answer: it blocks git in every project.

## What it does

`git_guard.sh` is a `PreToolUse` hook on `Bash`. It refuses (exit 2) the git
subcommands that create commits or move them to or from a remote — `commit`, `push`,
`pull`, `merge`, `rebase`, `cherry-pick`, `revert`, `am` — when the command targets a
CVS checkout. Every other project keeps git untouched, and reads (`git status`, `log`,
`diff`, `merge-base`) pass everywhere.

The target is any of:

- the session directory (`cwd` of the hook payload);
- an absolute path in the command: `git -C <dir>`, `cd <dir> && …`,
  `--work-tree=<dir>`, a pathspec; `~/`, `$HOME` and `${HOME}` are expanded;
- the relative argument of `-C` or `cd`, resolved against the session directory.

**Scope is auto-detected:** a directory is in a CVS checkout when it or one of its
parents holds `CVS/Root`. Every directory of a checkout carries one, and walking up
also covers a new directory not yet added to CVS. No path to configure, so no dead
guard after a move to another machine.

## Install

```bash
cp hooks/git-guard/git_guard.sh ~/.claude/hooks/
```

Then append the `PreToolUse` entry of `settings.snippet.json` to `hooks.PreToolUse`
in `~/.claude/settings.json`. Requires `jq`; uses `realpath -m` (GNU coreutils) when
available to normalise `..` and symbolic links.

## Configuration

Set variables in the `env` block of `~/.claude/settings.json`.

| Variable | Default | Meaning |
|---|---|---|
| `GIT_GUARD_EXTRA_ROOTS` | empty | Extra trees to guard that carry no `CVS/` metadata (an export, a copy), separated by spaces. A session under one of them, or a command that names one, is refused too. |

## Test

```bash
bash hooks/git-guard/test.sh
```

## Threat model & limits

- The hook filters the command text. It stops a model mistake, not a deliberate bypass.
- `git` is matched at the start of a command segment (start of line, after `;`, `|`,
  `&&`): `bash -c "git commit"`, `env … git commit` or `/usr/bin/git commit` are not
  seen.
- A path built at run time (a variable other than `HOME`, a glob, a subshell) is not
  resolved.
- If you really do keep a CVS checkout under git on purpose, this guard is not for you.

## Pairs with

- [`cvs-guard`](../cvs-guard/): refuses CVS writes; this one keeps git out of the same
  trees.
- [`cvs-checkout-state`](../cvs-checkout-state/): reports the checkout state at session
  start.
