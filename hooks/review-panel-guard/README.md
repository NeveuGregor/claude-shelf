# review-panel-guard

Enforces the output contract of the reviewers launched by the
[`review-panel`](../../skills/review-panel/) skill.

## Problem

A review run by parallel subagents is only useful if each reviewer ends with a verdict
you can consolidate. Left alone, a reviewer answers in prose, forgets the verdict line,
or "helps" by editing the code it was asked to judge.

## What it does

During an active review (the pointer written by the skill's `snapshot.sh`), for the
agents listed in `REVIEW_PANEL_AGENTS`:

| Event | Behaviour |
|---|---|
| `PreToolUse` `SubagentHandback` | Refuses the hand-back once if `review-<agent>.md` is missing or its first line is not exactly `VERDICT: PASS` or `VERDICT: CHANGES`. A single retry per subagent: after that, the skill records the gap. |
| `SubagentStop` | Same check, as a fallback for a subagent that ends without `SubagentHandback`. |
| `PreToolUse` on edit tools | A reviewer writes only its own `review-<agent>.md` in the active folder. Any other file is refused, code included. |

Outside a review, and for the main session, the hook does nothing, except that a
reviewer of the roster is refused any file write.

## Install

```bash
cp hooks/review-panel-guard/review_panel_guard.sh ~/.claude/hooks/
cp -r skills/review-panel ~/.claude/skills/
```

Then merge `settings.snippet.json` into `~/.claude/settings.json`: append its
`PreToolUse` and `SubagentStop` entries to your `hooks` arrays. Requires `jq`.

## Configuration

Same variables as the skill's `snapshot.sh`, to set in the `env` block of `settings.json`:

| Variable | Default |
|---|---|
| `CLAUDE_REVIEWS_DIR` | `$HOME/.local/state/claude-reviews` |
| `REVIEW_PANEL_AGENTS` | `sentinel code-reviewer cynic` |

## Test

```bash
bash hooks/review-panel-guard/test.sh
```

The bench runs in a temporary `HOME`, and also checks the contract between the skill
(`snapshot.sh`) and the hook on a disposable git repository.

## Threat model & limits

- A guardrail against a reviewer's mistake, not a security boundary: the reviewer's
  `Bash` is not covered.
- Claude Code's real retry of the subagent is not simulated by the test bench.
- The snippet was written from the script's contract and not yet exercised in a merged
  `settings.json`.
