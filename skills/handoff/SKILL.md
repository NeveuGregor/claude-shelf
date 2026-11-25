---
name: handoff
description: Writes a handoff note (context, CVS or git repository state if any, tried/failed, next step) before a /clear, outside the working directory, to be re-injected after /clear by the optional context-canary hook. Also use before a break of more than an hour - the prompt cache expires, and /handoff then /clear avoids re-reading the whole context on return. Usage - /handoff [optional note]
argument-hint: "[optional note]"
allowed-tools: Bash(cvs -q status:*), Bash(cvs -q diff:*), Bash(cvs -q -n update:*), Bash(cvs log:*), Bash(cvs annotate:*), Bash(cvs history:*), Bash(git status:*), Bash(git diff:*), Bash(git log:*), Bash(git branch:*), Bash(bash ~/.claude/skills/handoff/scripts/path.sh), Bash(bash ~/.claude/skills/handoff/scripts/state.sh), Write
---

Context:
- Directory: !`pwd`
- Date: !`date '+%Y-%m-%d %H:%M'`
- Handoff file: !`bash ~/.claude/skills/handoff/scripts/path.sh`

Repository state:
!`bash ~/.claude/skills/handoff/scripts/state.sh`

Under CVS, status, diff and untracked files query the server: they are not run up front. If the state of the files matters for resuming: `cvs -q status | grep "^File:" | grep -v "Up-to-date"`, `cvs -q -n update | grep "^? "`, `cvs -q diff -u <file>`.

## Workflow

Write (or overwrite) the handoff file given above, exact path, with these sections:

1. **Goal** - what we are trying to accomplish, in one or two sentences.
2. **Problem** - the precise problem being solved.
3. **Key files** - exact path + role of each file in the task, and what was changed in it during this session. Under CVS, their status (Locally Modified, Needs Patch, Needs Merge, new file not added); under git, their git status.
4. **Tried and failed** - each abandoned lead in one line: what was tried + why it failed. Do not drop anything because it failed: that is exactly what prevents trying the same lead again.
5. **Decisions and constraints** - what was settled and why, and the rules to follow (user instructions, conventions, limits).
6. **Verified vs hypotheses** - explicitly separate what is verified (tested, confirmed by reading the code or by running it) from what remains an untested hypothesis. Never present a hypothesis as an established fact.
7. **Next step** - the concrete next action, precise enough to be resumed without re-reading the whole history. Include the repro command if applicable, and the criterion that marks the task as done.

User note: $ARGUMENTS

## Strict rules

- Never write the handoff in the working directory: a `handoff.md` at the root would end up in a `git add -A`, or show up as `?` under CVS and could get added from the IDE.
- The repository state above is informational: cross-check it against the conversation history, do not copy it as is. Under CVS, the status covers the whole repository: cite only the files related to the task, and flag separately the "Needs Patch" or "Needs Merge" files that could get in the way of a commit.
- No secrets in the handoff: no password, no token, no content of credential files. Nor the context canary's words (if the canary hook is installed).
- Do not omit anything for the sake of brevity: a handoff that is too short forces the next session to ask for everything again.
- A skill cannot trigger `/clear`: once the file is written, you still have to type `/clear` (or open a fresh session).

Once the file is written, confirm the path and add one line: "Type /clear: the handoff will be re-injected into the new session. Without the optional canary hook installed, just ask to read this file."
