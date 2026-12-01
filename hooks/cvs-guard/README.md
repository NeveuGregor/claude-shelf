# cvs-guard

## Problem

On a CVS-versioned codebase, a commit, a tag or even an `update` run by an agent
changes the shared repository or rewrites the working copy behind your back. You want
Claude to read the history freely, but leave every write to you.

## What it does

`cvs_guard.sh` is a `PreToolUse` hook on `Bash`. It refuses (exit 2) any command that
runs a CVS write subcommand or one of its synonyms: `commit`, `add`, `remove`, `tag`,
`rtag`, `import`, `export`, `release`, `update`, `checkout`, `admin`, `watch`, `edit`…

- Reads pass: `status`, `diff`, `log`, `rlog`, `annotate`, `history`.
- The dry run passes: `cvs -n update`, also grouped (`-nq`, `-qn`) and behind global
  options (`cvs -d /repo -nq update`). Each occurrence is neutralised on its own, so
  `cvs -n update && cvs update` is still refused.
- `cvs` is matched anywhere as a word (`/usr/bin/cvs`, `bash -c "…"`, `env … cvs`,
  `(cvs …)`), behind global options with or without an argument (`-d /repo`), and
  across a line continued with `\`.
- A lone `grep` on one line is exempt, so you can search for `cvs tag` in code, unless
  it carries a separator, a redirection, a substitution or an unmatched quote.

## Install

```bash
cp hooks/cvs-guard/cvs_guard.sh ~/.claude/hooks/
```

Then merge `settings.snippet.json` into `~/.claude/settings.json`: append its
`PreToolUse` entry to your `hooks.PreToolUse` array and its rules to
`permissions.deny`. Requires `jq`.

## Configuration

None. The guard is global: it applies to every directory, so it can never be a dead
guard on a wrong path.

## Test

```bash
bash hooks/cvs-guard/test.sh
```

## Threat model & limits

- The hook filters the command text. It stops a model mistake, not a deliberate bypass
  (a variable holding `commit`, an alias, a script file that calls cvs).
- A mere mention of a write command is refused too: an `echo`, a heredoc or a commit
  message that quotes `cvs commit`. Write such text with Edit or Write, or search it
  with Grep or a lone `grep`.
- The `permissions.deny` rules in the snippet are a second layer for the plain forms
  (`cvs commit …`, `cvs tag …`, `cvs checkout …`); the hook covers the rest.

## Pairs with

- [`git-guard`](../git-guard/): keeps git writes out of CVS checkouts.
- [`cvs-checkout-state`](../cvs-checkout-state/): tells Claude what is modified in the
  checkout without running any cvs command.
