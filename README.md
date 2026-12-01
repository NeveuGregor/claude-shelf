# claude-shelf

A library of building blocks for [Claude Code](https://claude.com/claude-code): agents,
skills, hooks, rules, output styles and mods. Take the one you need, leave the rest.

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
| [`review-panel`](skills/review-panel/) | Runs several reviewer agents in parallel on a shared snapshot of your change and consolidates their PASS/CHANGES verdicts. Pairs with `review-panel-guard`. |
| [`frictions`](skills/frictions/) | Reviews the last N days of sessions for friction (repeated corrections, hook refusals, denied tool calls, interruptions) and proposes fixes. |
| [`frictions-followup`](skills/frictions-followup/) | Walks through the last frictions report with you and applies the proposals you accept. |
| [`forge-prompt`](skills/forge-prompt/) | Interviews you in short rounds, then writes a ready-to-use prompt for a Claude tool. |
| [`forge-agent`](skills/forge-agent/) | Interviews you in short rounds, then writes a complete Claude Code subagent. |
| [`yes-or-guez`](skills/yes-or-guez/) | Quick Yes / Meh / Guez verdict on a repo, library or dev tool. |
| [`mem-maintenance`](skills/mem-maintenance/) | Audits a project's persistent memory folder: secrets, stale or redundant memories. |
| [`new-project`](skills/new-project/) | Starts a project from scratch: license, source-file headers, UTF-8. |
| [`unslop`](skills/unslop/) | Turns AI-looking UI into a designed interface. Third-party, see `THIRD-PARTY.md`. |

## Hooks

Guardrails that run outside the model, so they hold even when an instruction in a
`CLAUDE.md` is forgotten. Each hook has its own README (problem, behaviour, limits), a
`test.sh` bench and a `settings.snippet.json` to merge into `~/.claude/settings.json`.
Install: copy the script to `~/.claude/hooks/`, merge the snippet. Most need `jq`.

| Hook | What it does |
|---|---|
| [`browse-guard`](hooks/browse-guard/) | Restricts browser automation (Playwright or DevTools MCP, headless scripts) to allowed hosts, `localhost` by default. |
| [`canary`](hooks/canary/) | Detects context degradation in long sessions with a 6-word password, and triggers a handoff before quality drops. |
| [`cvs-checkout-state`](hooks/cvs-checkout-state/) | Tells Claude, at session start, which files you changed but have not committed, read from `CVS/Entries` without a slow `cvs update`. |
| [`cvs-guard`](hooks/cvs-guard/) | Refuses every CVS write (commit, tag, update...), lets reads and `cvs -n update` through. |
| [`direct-access-guard`](hooks/direct-access-guard/) | Makes Claude add the direct-access guard line to each legacy PHP include or class file it creates. |
| [`git-guard`](hooks/git-guard/) | Refuses git write commands inside or next to a CVS checkout. |
| [`iso-guards`](hooks/iso-guards/) | Keeps ISO-8859-1 files from being corrupted by a UTF-8 toolchain (hook flavour of the `encodings` mod). |
| [`license-guard`](hooks/license-guard/) | Denies the creation of a source file that lacks the license header. |
| [`mysql-readonly`](hooks/mysql-readonly/) | Lets Claude run read-only `mysql` queries without ever seeing credentials; denies anything else. |
| [`readonly-mount-guard`](hooks/readonly-mount-guard/) | Refuses edits made through a read-only mounted view of your checkout, and names the real path to edit. |
| [`review-panel-guard`](hooks/review-panel-guard/) | Enforces the verdict contract of the `review-panel` reviewers: one file, first line `VERDICT: PASS` or `VERDICT: CHANGES`. |
| [`secrets-guard`](hooks/secrets-guard/) | Refuses reads of credential files and of the secrets vault, through Read, Grep and Bash alike. |
| [`syntax-gate`](hooks/syntax-gate/) | Runs a syntax check after each Edit or Write (php, js, py, sh, json, xml) and sends the error back at once. |
| [`vue-style-guard`](hooks/vue-style-guard/) | Refuses `<style>` blocks and inline `style` attributes in Vue single-file components. |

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

## Credits

By [Grégor Neveu](https://github.com/NeveuGregor). The `encodings` mod is co-authored with
[Quentin](https://github.com/dev-quentin), whose original hooks the ISO-8859-1, license-header
and Vue-style guards grew from. See `CONTRIBUTORS.md`.
