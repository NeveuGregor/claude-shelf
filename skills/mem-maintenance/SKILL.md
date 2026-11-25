---
name: mem-maintenance
description: Maintenance of the project's persistent memory folder (~/.claude/projects/<project>/memory/) — secrets, automated, stale or journal-style memories — read first, writes only after the diffs are approved. Triggered only by /mem-maintenance, never on its own.
disable-model-invocation: true
---

# /mem-maintenance — triage of the project's persistent memories

Maintain this project's memory folder
(`~/.claude/projects/<project>/memory/`): read first, write only after
I have approved the diffs.

## Triage criteria, in order of examination

1. **SECRET**: any sensitive value (password, token, key) → delete it or
   replace it with a pointer to the mechanism that makes it unnecessary
   (hook, config). Report these to me first, before anything else.
2. **OBSOLETE-AUTOMATED**: a memory describing a precaution that a hook,
   a Semgrep/phpcs rule or a skill now guarantees → archive. Check the
   actual coverage first (name the hook/rule in the verdict); no
   deletion on a hunch.
3. **STALE**: a memory describing a state that has changed (rule
   severity, config, path, alias) → fix or archive. Check the real state
   on disk; don't take the memory's word for it.
4. **JOURNAL**: the story of a piece of work (phases, steps, bugs fixed
   along the way) → extract the doctrine (decision + quantified
   justification, 1-3 lines), merge it into a reference memory, archive
   the story.
5. **DOCTRINE / INVARIANT**: a quantified decision, an environment
   invariant, a ritual that is not automated → keep. Condense if over
   ~1500 characters without good reason.

## Procedure

1. List the files with size and date. Read each one.
2. Table: file → verdict (+ one-line justification). Present it to me
   and WAIT for my approval.
3. Archive = move to `~/.claude/backups/memories-YYYYMMDD/`, never
   delete (except a pure SECRET, category 1).
4. Update the MEMORY.md index: remove orphaned entries, add new
   references.
5. Summary: characters before/after, list of archived files.

## Rules

- A memory keeps its place if losing it would make a mistake come back
  or force a re-exploration of an already quantified decision. Otherwise
  it goes.
- Never a play-by-play of a piece of work in memory: decisions, not
  history.
- Diff before any write; nothing other than the memory folder and
  MEMORY.md is touched.
