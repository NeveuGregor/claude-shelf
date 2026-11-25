---
paths:
  - "**/*.php"
---

# PHP code convention

The style is based on PSR-12 and is checked mechanically by `phpcs.xml`
(blocking hook) and `phpcs-audit.xml` (occasional audit, on every project
that has it): do not duplicate it here.

## Judgment (cannot be automated)

- `declare(strict_types=1)` is not required.
- Comment only when the logic is not obvious; never restate the code in prose; never on a function/method that is already self-explanatory.
- Names (functions, variables, properties): short, readable, meaningful, with no article/possessive and no rare abbreviation.
- `try...catch` for recoverable errors; catch a specific exception except at the application entry point; omit the `catch` parameter when it is unused.
- `foreach` to iterate over collections.
- `final` by default for a class not meant to be extended (requires knowing whether it is extended elsewhere in the codebase, which cannot be checked statically).
- Logic goes in the class responsible for its domain (Helper/ORM/Model/View/Controller).
- Shortcuts `if($x)`/`if(!$x)` rather than an explicit comparison to `true`/`false`; add a comment when `==`/`!=` is used.
- Ternary for a simple (1 level) conditional return/assignment; `??`/`?->` when the context allows.
- Ajax and API: `session_write_close()` as soon as the session is no longer needed.

## Not automated (decision pending)

- Class member order (constants/properties before methods), an `if` ending in `return` without `else`, ternary/`??`/`?->` required when applicable: existing Slevomat sniffs (`Classes.ClassStructure`, `ControlStructures.EarlyExit`, `ControlStructures.Require{Ternary,NullCoalesce,NullSafeObject}Operator`) are not installed. Decide again if the need resurfaces.
- Nested ternaries, interpolation rather than concatenation, `intval()`/`strval()`/etc. rather than casts: no standard sniff identified (neither core nor Slevomat). It would need a custom sniff, not implemented on principle.
