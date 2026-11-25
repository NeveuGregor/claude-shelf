# claude-shelf

A library of building blocks for [Claude Code](https://claude.com/claude-code): agents,
skills, rules, output styles and mods. Take the one you need, leave the rest.

Every brick is self-contained. The layout mirrors `~/.claude/`, so installing a brick
means copying it to the same place:

```bash
cp agents/cassandra.md ~/.claude/agents/            # an agent
cp -r skills/handoff ~/.claude/skills/              # a skill
cp output-styles/corvus.md ~/.claude/output-styles/ # an output style
```

Restart Claude Code (or run `/agents`, `/skills`) to pick it up.

## Agents

| Agent | What it does |
|---|---|
| [`cassandra`](agents/cassandra.md) | Pre-mortem: assumes the project already failed, then works back to the causes. |
| [`code-reviewer`](agents/code-reviewer.md) | Pre-commit review: readability, language conventions, tests, obvious security surface, over-engineering. |
| [`cynic`](agents/cynic.md) | Challenges a design decision; hunts over-engineering and defends the simplest thing that works. |
| [`sentinel`](agents/sentinel.md) | Security audit of a change: injections, XSS, hard-coded secrets, authn/authz, I/O handling. |
| [`verifier`](agents/verifier.md) | Checks a batch of work against objective acceptance criteria. Read-only, fixes nothing. |
| [`websearch`](agents/websearch.md) | Quick, sourced web research with a short synthesis and URLs. |

## Skills

| Skill | What it does |
|---|---|
| [`handoff`](skills/handoff/) | Writes a handoff (context, repo state, tried and failed, next step) before a `/clear`. |
| [`frictions`](skills/frictions/) | Reviews the last N days of sessions for friction (repeated corrections, hook refusals, denied tool calls, interruptions) and proposes fixes. |
| [`frictions-followup`](skills/frictions-followup/) | Walks through the last frictions report with you and applies the proposals you accept. |
| [`forge-prompt`](skills/forge-prompt/) | Interviews you in short rounds, then writes a ready-to-use prompt for a Claude tool. |
| [`forge-agent`](skills/forge-agent/) | Interviews you in short rounds, then writes a complete Claude Code subagent. |
| [`yes-or-guez`](skills/yes-or-guez/) | Quick Yes / Meh / Guez verdict on a repo, library or dev tool. |
| [`mem-maintenance`](skills/mem-maintenance/) | Audits a project's persistent memory folder: secrets, stale or redundant memories. |
| [`new-project`](skills/new-project/) | Starts a project from scratch: license, source-file headers, UTF-8. |
| [`unslop`](skills/unslop/) | Turns AI-looking UI into a designed interface. Third-party, see `THIRD-PARTY.md`. |

## Rules

Language conventions loaded only when Claude reads or writes a file of that type:
[`convention-php`](rules/convention-php.md), [`convention-js`](rules/convention-js.md),
[`convention-css`](rules/convention-css.md), [`convention-html`](rules/convention-html.md).
Copy them to `~/.claude/rules/`.

## Output styles

| Style | Persona |
|---|---|
| [`corvus`](output-styles/corvus.md) | A world-weary cyberdeck AI riding along with its runner: jabs first, then delivers solid work. For coding sessions. |
| [`aeon`](output-styles/aeon.md) | A millennia-old ghost in the machine, philosophical and cryptic. For tabletop RPGs, philosophy and off-the-clock talk. |

Copy one to `~/.claude/output-styles/`, then select it in the output style setting (`/config`).

## Mods

| Mod | What it does |
|---|---|
| [`encodings`](mods/encodings/) | Lets Read, Edit and Write work on ISO-8859-1 files without corrupting them. Install notes in its README. |

## Method

[`METHOD.md`](METHOD.md): the rules behind these guardrails (zero-noise calibration,
test a guardrail by violating it, and so on).

## License

CeCILL-B (see `LICENSE`), except third-party content listed in `THIRD-PARTY.md`.
Contributors: see `CONTRIBUTORS.md`.
