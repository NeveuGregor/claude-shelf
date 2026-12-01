# canary

Detects context degradation in long Claude Code sessions, and hands the work over to a fresh session before the quality drops.

## Problem

In a long session the context fills up, gets compacted, and the model slowly loses what it was told at the start: instructions, constraints, decisions. Nothing tells you when. You notice it afterwards, by the mistakes.

## What it does

At session start, `canary_start.sh` injects a **6-word password** into the context. Only salted hashes of the words are stored, in `CANARY_SECRETS_DIR` (a `700` directory, out of Claude's read reach). Every `CANARY_EVERY` answers, `canary_stop.sh` asks for **one** of the words, never the same one twice: otherwise the answer would put the whole password back into the recent context and the canary would never die.

| Outcome | What happens |
|---|---|
| Right word | Session goes on, with a `🐤 Canary OK` message. |
| Wrong word, or no answer | The model is told to write a handoff in `CANARY_HANDOFF_DIR` (`handoff-<key>.md`, format of the [`handoff`](../../skills/handoff/) skill). The hook adds a **mechanical extract** (`handoff-<key>.mech.md`: first request, files touched by Edit/Write) taken from the transcript, not from the model's memory. A `notify-send` notification is shown if the tool exists. You type `/clear`, and the handoff is re-injected into the new session. |
| 6 words used up | Handoff on principle: the session is long. |
| Compaction | Nothing is re-injected, on purpose: a compaction is exactly the event to detect. `canary_compact.sh` arms the canary so the question falls at the next Stop, without waiting for `CANARY_EVERY` answers. |

A voluntary `/handoff` writes to the same place; `/clear` re-injects it the same way, announced as voluntary (the "degraded context" wording only appears when the mechanical extract exists, i.e. when the canary died). After a `/clear`, the new session starts with a fresh password.

State machine (per session, in the vault): `idle` (counts turns) → `probing` (question asked, answer compared to the hash) → `handoff` (model writes the handoff) → `dead` (non-blocking reminder at every turn: type `/clear`). Every blocking step advances the phase, so no phase blocks twice in a row.

## Install

Requires bash, `jq` and GNU coreutils (`sha256sum`, `shuf`, `stat -c`). `notify-send` is optional.

```bash
mkdir -p ~/.claude/hooks
cp hooks/canary/canary_*.sh ~/.claude/hooks/
```

Then merge `hooks/canary/settings.snippet.json` into `~/.claude/settings.json`: add each entry to the matching array (`SessionStart`, `Stop`, `PostCompact`, `permissions.deny`, `permissions.allow`) without replacing what is already there.

- `deny Read(~/.claude-secrets/**)` keeps the vault out of Claude's `Read` tool. It does **not** cover `Bash` (`cat`) nor `Grep`: install [`secrets-guard`](../secrets-guard/) too.
- `allow Edit(~/.local/state/claude-canary/**)` lets the model write the handoff without a prompt.

Optional but recommended: install the [`handoff`](../../skills/handoff/) skill, which writes the voluntary handoff and uses the same file name.

Disable: remove the three hook entries from `settings.json`.

## Configuration

Set variables in the `env` block of `settings.json` (a hook inherits it), for example:

```json
{ "env": { "CANARY_EVERY": "10" } }
```

| Variable | Default | Meaning |
|---|---|---|
| `CANARY_SECRETS_DIR` | `$HOME/.claude-secrets/canary` | Vault: per-session state with the salted hashes. **Security**: keep it under the directory covered by the `deny Read` rule and by `secrets-guard`; if you move it, move both rules with it. |
| `CANARY_HANDOFF_DIR` | `$HOME/.local/state/claude-canary` | Handoffs written when the canary dies (and by `/handoff`). Keep it out of any repository (a handoff would end up in a commit) and keep the `allow Edit` rule in line with it. The `handoff` skill reads the same variable. |
| `CANARY_EVERY` | `15` | One question every N answers (continuation turns forced by other Stop hooks are not counted). With 6 words, the handoff is triggered on principle after 6 x N answers. |

Quick try: `CANARY_EVERY=2 claude`.

Coupling with another Stop hook (optional): if a hook of yours analyses files at the end of a turn and queues them in `/tmp/claude-semgrep-queue-<session_id>` (a non-empty file, or renamed `<file>.<timestamp>` once taken), the canary postpones its question, for 3 turns at most, so that its instruction does not get mixed with that hook's block. No such file, no effect. That path is a contract: change it on both sides or not at all.

## Test

```bash
bash hooks/canary/test.sh                      # the hooks next to the script
bash hooks/canary/test.sh ~/.claude/hooks      # the installed copy (liveness check after install)
```

The test runs the three hooks on simulated SessionStart, Stop and PostCompact events and a JSONL transcript, in a temporary `HOME` (nothing real is read or written, `notify-send` is stubbed). It covers: the question at the Nth turn, right and wrong answers, the interrupted question, the postponement, the handoff and its re-injection after `/clear`, the exhaustion of the 6 words, `PostCompact`, a `cd` during the session, background jobs launched from the same directory, and invalid session ids. When the `handoff` skill is present in the repository, it also checks that its `path.sh` resolves to the file the hooks use. Output: `OK`/`KO` per case and a final `Result: N OK, M failure(s)`; exit 1 on any `KO`.

## Threat model & limits

- **It is a heuristic, not a boundary.** It detects a model that lost its start-of-session context; it does not stop a model that wants to cheat. The words are in the model's context by design (and may also sit in the session transcript on disk): "answer from memory" is an instruction, not an enforcement.
- **The hashes are not the protection.** The word list is small (about 80 words), so the salted hashes can be brute-forced in an instant by anyone who can read them. What matters is that the vault cannot be reached: `700` directory, `600` state files, `deny Read`, and `secrets-guard` for `Bash` and `Grep`. Without that pairing a model with a shell can recompute the words and the canary proves nothing.
- **False positives cost a handoff.** A model that answers in another format, or not at all, is treated as dead. That is the intended trade-off: the price is a `/clear` with a handoff.
- **No state, no check.** Sessions opened before the install are not checked. A missing `jq` or coreutils makes the hooks exit silently: run the test against the installed copy after install, and after moving machines.
- `session_id` is used as a file name, so anything that is not `[A-Za-z0-9-]` is refused (no path traversal into the vault).
- State and archived handoffs older than 30 days are deleted at session start.
- There is no locking: two Stop events of one session at the same instant are not expected; state writes are atomic (`mv`).
- Linux with GNU coreutils; not tested on macOS or BSD.

## Pairs with

- [`secrets-guard`](../secrets-guard/): blocks `Read`, `Grep` and `Bash` access to `~/.claude-secrets`, the vault of this canary. The two bricks pair: the canary's security model assumes it.
- [`handoff`](../../skills/handoff/) skill: voluntary handoff in the same `handoff-<key>.md` file; its `path.sh` finds the key the canary records.
