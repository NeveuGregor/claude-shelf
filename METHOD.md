# Method — building Claude Code guardrails that hold

The method behind this library, independent of any one brick.

- **Zero-noise calibration is the entry ticket for a hook.** A rule or a hook only
  deserves to block if it raises zero findings on a representative sample of healthy
  code. Without that proof it is a candidate, not a guardrail: noise on legitimate code
  kills trust in the guardrail faster than it protects anything.

- **Test a guardrail by violating it, before trimming the prose around it.** A hook
  that has never received the payload that should trigger it is not verified, it is
  assumed. Proof comes from watching it refuse something, not from re-reading it.

- **Validate inside the harness, not only on disk.** A well-formed file (`SKILL.md`
  present, valid JSON, `semgrep --validate` green) can still fail to load, fail to
  match, or match for the wrong reasons. `/skills`, a real run of the hook, a real
  invocation of the command: that is what counts, not the shape of the file.

- **Decision records live on disk, not only in session memory.** A doctrine ("why no
  phpstan hook", "why this sample rather than another") must outlive the session that
  produced it. Otherwise every restart reinvents it or, worse, decides differently
  without knowing a decision already existed.

- **A hook's scope is the rule's scope, no more, no less.** A hook that is too broad
  blocks unrelated code; one that is too narrow lets through what it should block.
  Both are bugs, not tolerance settings.

- **A decision taken is not a decision carried out.** "We said we would do X" is only
  true once X is on disk, tested and dated. Until then it is an intention, and should
  be treated as one, not as a fact.

- **Hooks for checkable invariants, skills for procedures, prose (CLAUDE.md) for
  judgment.** A hook can only accept or refuse mechanically. Anything that needs a
  contextual call (a Semgrep rule at WARNING rather than ERROR, an architecture
  choice) does not belong in a hook: it stays as readable doctrine.

- **A guardrail shipped without its liveness test is a dead guardrail on the move.**
  Changing machines changes the paths that scope-bound hooks take for granted, and a
  hook that silently exits 0 on a wrong path never reports its own failure. Shipping a
  hook without the payload that proves it matches on the new machine ships a false
  sense of protection. The validation payload is part of the deliverable, not an
  optional extra.

---

In this library, the last rule is enforced: every hook brick ships with the test that
feeds it the payload it must refuse. A hook without its test is a hook delivered
unverified.
