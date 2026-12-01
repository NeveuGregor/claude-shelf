---
name: review-panel
description: Parallel review of a change by the reviewers in REVIEW_PANEL_AGENTS (default sentinel, code-reviewer, cynic) on a common snapshot kept outside the source tree, with PASS/CHANGES verdicts consolidated. Triggered only by /review-panel, never on its own. Usage - /review-panel [slug] [files...] [-- why] | /review-panel --dir <path>
argument-hint: "[slug] [files...] | --dir <path>"
disable-model-invocation: true
allowed-tools: Bash(bash ~/.claude/skills/review-panel/scripts/snapshot.sh *)
---

You orchestrate a review. You never write code, you fix nothing, you commit nothing, and there is no fix loop.

Arguments: `$ARGUMENTS`

1. **Snapshot**, alone in the Bash call, from the checkout:
   - `--dir <path>` at the start of the arguments: resume an existing folder, which already holds `change.diff` and `scope.md`.
     `bash ~/.claude/skills/review-panel/scripts/snapshot.sh --dir ${CLAUDE_SESSION_ID} <path>`, then step 3.
   - Otherwise: the files of the change are those in the arguments, failing that those modified in this conversation. If you cannot find them, ask. The slug is 2 to 4 words drawn from the subject.
     `bash ~/.claude/skills/review-panel/scripts/snapshot.sh ${CLAUDE_SESSION_ID} <slug> <files...>`
   - Output: line 1 = the folder (absolute path), then one `<agent> <model>` line per reviewer.
   - Script failure: stop and report its message as is.
   - `change.diff` carries the VCS bytes (ISO-8859-1 included): never write or rewrite it yourself.
2. **`scope.md`** (Write, in the folder): what changed and why, drawn from the arguments and the conversation, in a few lines. List the files concerned and the points to watch. No judgment, no verdict.
3. **Launch in a single message**: one Agent call per reviewer, all in the same reply.
   - `subagent_type` = the agent; `model` = the one the script printed (omitted if empty).
   - Exact prompt, with `<folder>` and `<agent>` filled in:

     ````
     Review folder: <folder>. Read scope.md and change.diff in it, then write exactly one file, <folder>/review-<agent>.md. This contract overrides your usual output format and your read-only rule, for that one file only: you modify nothing else, never any code.

     VERDICT: PASS | CHANGES

     ## Findings
     1. <path:line> <problem, impact, expected fix>

     ## Notes
     Non-blocking observations. Optional.

     ## Obstacles encountered
     One line per obstacle, or None.

     Line 1 is exactly `VERDICT: PASS` or `VERDICT: CHANGES`. CHANGES only for a blocking problem introduced or worsened by the change. Findings lists only those, `None.` if there are none (the PASS case). A pre-existing problem goes in Notes. A failing deterministic check (static analysis, linter) is always CHANGES.
     ````
4. **Collection.** Wait for all reviewers. As each agent finishes:
   - read the first line of `<folder>/review-<agent>.md`;
   - move its status from `pending` to `pass`, `changes`, `invalid` (line 1 ≠ `VERDICT: PASS` or `VERDICT: CHANGES`) or `missing`;
   - rewrite `state.json` in full, never partially: `{"stage": "review", "reviews": {"<agent>": "<status>", …}}`.

   A `missing` or `invalid` file once every reviewer has finished: `stage` → `incomplete`, stop and say which, without relaunching.
5. **Recap**, then `stage` → `done`:
   - one line per reviewer: `<agent>: PASS` or `<agent>: CHANGES`;
   - all PASS → "OK to commit";
   - at least one CHANGES:
     - consolidate the findings of the `CHANGES` files, deduplicating them: same `path:line` and same problem = a single finding, citing its reviewers;
     - sort them by severity, exploitable flaw first;
     - keep for each one the `path:line`, the problem and the expected fix;
     - add the Notes only if they shed light;
     - end by asking whether you should fix, and fix nothing without an answer.

`state.json` is a data source for other tools: keep exactly this shape, `stage` ∈ `review` | `incomplete` | `done`. Moving to `incomplete` or `done` also closes the review for the optional `review-panel-guard` hook (`review_panel_guard.sh`).
