# vue-style-guard

## Problem

Some teams keep every bit of CSS out of Vue single-file components: styles live in
shared stylesheets, never in a `<style>` block or an inline `style` attribute. A model
adding a quick `style="..."` or a scoped `<style>` breaks that rule in one line, and the
violation is easy to miss in review.

## What it does

`vue_style_guard.sh` is a `PreToolUse` hook on `Edit`, `Write` and `MultiEdit`. For a
`.vue` file under the roots it denies the edit when the text it introduces contains:

- a `<style>` block (any case, with attributes such as `scoped` or `lang`);
- a `style=`, `:style=` or `v-bind:style=` attribute (`font-style=` and similar are not
  matched).

It judges what the edit actually introduces (`content` for `Write`, `new_string` for
`Edit`, every `new_string` for `MultiEdit`), not what is already on disk: a file that
already holds CSS can still be edited elsewhere, and a `<style>` added to a clean file is
caught. Adapted from a `vue_no_style.sh` hook by Quentin (@dev-quentin), whose original re-read the file
as it was before the edit for `Edit` and so only saw a `<style>` the edit added if the
file already had one.

## Install

```bash
mkdir -p ~/.claude/hooks
cp hooks/vue-style-guard/vue_style_guard.sh ~/.claude/hooks/
```

Then merge `settings.snippet.json` into `~/.claude/settings.json`: append its
`PreToolUse` entry to your `hooks.PreToolUse` array. Requires `jq`.

Hooks inherit the `env` block of `settings.json`, where you override the variable below.

## Configuration

| Variable | Default | Meaning |
|---|---|---|
| `VUE_STYLE_GUARD_ROOTS` | `$CLAUDE_PROJECT_DIR`, else the current directory | Space-separated directories the rule applies to. `.vue` files elsewhere pass. |

The default is the current project, so the guard is live as soon as it is wired. In a
project with no `.vue` file it never fires.

## Test

```bash
bash hooks/vue-style-guard/test.sh
```

Forged `Write`, `Edit` and `MultiEdit` payloads in a throwaway directory: every style
form denied, clean components and look-alike attributes accepted, edits judged on the
introduced text, outside the roots, default scopes.

## Threat model & limits

- It matches text, not Vue syntax: a style written in a way the two patterns do not see
  (built by string concatenation in a script, a CSS-in-JS call) is not caught.
- A `<style` inside a comment or a string of the introduced text is denied too.
- A guardrail against a model mistake, not a policy engine: a Bash write to the file
  bypasses it.

## Pairs with

- [`syntax-gate`](../syntax-gate/): another cheap, deterministic check on edited files.
- [`license-guard`](../license-guard/): the same "refuse at write time" style for headers.
