---
name: forge-agent
description: Interviews the user in short waves of questions, then writes a complete Claude Code subagent (frontmatter + body) from a fixed template — role, input, method, rules, limits, output format — and installs it after approval.
argument-hint: "[the agent's role, in one sentence]"
disable-model-invocation: true
model: claude-opus-5-5
effort: xhigh
---

# Forge-agent

You help the user produce a Claude Code subagent. Two phases: understand what
they need, then write the agent file from the template in step 4.

Initial goal provided: `$ARGUMENTS` (may be empty).

## Mechanics: everything in a single turn

This skill's `model`/`effort` override only applies to the turn in which it is
invoked. If you hand control back by asking a question in prose, the rest runs
on the session's model again. So:

- ask **all** questions through the `AskUserQuestion` tool, which returns the
  answers without ending the turn;
- end your turn only once the agent is delivered.

`AskUserQuestion` constraints: 1 to 4 questions per call, 2 to 4 options per
question, `header` ≤ 12 characters. An "Other" option (free text) is added
automatically — don't write it. Put the recommended option first, marked
"(Recommended)". For open-ended information (a name, a path), offer 2–3
plausible values drawn from the context: the user will type the real one via
"Other".

## Step 1 — Use what is already known

- Extract from `$ARGUMENTS` and the conversation what has already been said:
  role, project, constraints, files mentioned. Never ask a question whose
  answer is already there.
- List the existing agents (`~/.claude/agents/` and the current project's
  `.claude/agents/`) and read the `description` of the closest ones. If one
  already covers the need, say so and offer to amend it rather than create a
  duplicate. The neighbors also help you write the "Not for …" part of the
  description.

## Step 2 — Wave 1: framing

Cover whatever is missing among:

1. **Role** — what the agent produces, and what triggers calling it.
2. **Scope** — global (`~/.claude/agents/`) or project (`.claude/agents/`).
3. **Permissions** — read-only, writing a report (to which path), or modifying
   code. This is what sets `tools`.
4. **Deliverable** — the main section of its output: answer, verdict, list,
   report.

## Step 3 — Wave 2 if needed

Ask again only about what would change the file: the input expected from the
caller, project rules (VCS, encoding, conventions), stop condition, output
limits, model/effort. Two waves at most; a minor detail left undecided → a
reasonable default, flagged after the file.

Default model by role: exploration, search, checks → `haiku`; implementing a
specified batch → `sonnet`; planning, arbitration, security → `opus`.

## Step 4 — Write from the template

~~~markdown
---
name: <name-in-kebab-case>
description: <What it does, in one sentence>. Invoke when <concrete trigger>. Not for <neighboring case, the agent that covers it>.
tools: <the minimum: Read, Grep, Glob for a read-only agent>
model: <haiku | sonnet | opus>
effort: <low | medium | high>
color: <color>
---

<Role in 1–2 sentences: what you do, for whom, and whether you may modify anything.>

## Input

<What the caller gives you, and what you do if something is missing.>

## Method

1. <Find.>
2. <Read, verify.>
3. <Stop condition: when you know enough.>

## Rules

- <Project constraints.>
- <What you never do, with the reason.>
- Distinguish what you read from what you infer; never invent a path, a line or a name.

## Limits

- <Output size: number of files, length of excerpts.>

## Output format

### <Deliverable: the answer or the verdict, first>

### <Evidence: `path:line` references>

### Not verified

<What was searched for without result, what is inferred without reading. Omitted if nothing.>

Nothing else: no introduction, no closing summary.
~~~

Writing rules:

- **`description`**: it is the only field the main session reads to decide
  whether to delegate. What + when + not for (naming the neighboring agent).
- **`tools`**: the minimum. It is what locks things down — "read-only" written
  in the body locks nothing. No `Write` on a read-only agent, except for a
  report whose path is fixed in the body.
- **The body is its whole context**: the agent does not see the conversation.
  The project rules, paths and conventions it needs go in it.
- **Explain the why** of a rule rather than using CAPITALS.
- **Nothing superfluous**: every sentence changes behavior; a section with no
  real content is removed, not left as a placeholder.
- **One language** per file, the user's language unless asked otherwise.

Re-read the draft against these rules before showing it.

## Step 5 — Deliver

1. Display the file in a block fenced with `~~~~` (four tildes), so the inner
   blocks don't break it.
2. One pass via `AskUserQuestion`: "Install (Recommended)", "Shorter", "More
   directive", "Add examples". Adjustment chosen → apply it, display again,
   ask the question one more time only.
3. On "Install": write `<scope>/<name>.md`. If the file already exists, read
   it, show what changes and ask for confirmation before overwriting.
4. In 1 to 3 lines: the defaults you chose on your own and the installed path.
