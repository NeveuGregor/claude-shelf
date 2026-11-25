---
paths:
  - "**/*.js"
  - "**/*.mjs"
  - "**/*.cjs"
  - "**/*.ts"
  - "**/*.vue"
---

# JavaScript code convention

Checked mechanically by `eslint.config.js` (blocking hook) and
`eslint.audit.config.js` (occasional audit, on every project that has it):
do not duplicate it here.

## Judgment (cannot be automated)

- Prefer ES6+ when the target browsers support it.
- `push()` to append to an array (no rule bans indexed assignment).
- `async`/`await` for sequential asynchronous code; `.then()/.catch()` for parallel code (`Promise.all()`).
- Comment only when not obvious; never restate in prose; never on a self-explanatory function; `//` by convention (there is no `#` equivalent to ban in JS).
- Short, readable, meaningful names with no article/possessive and no rare abbreviation.
- Arrow functions reserved for callbacks (when `this` is not needed).
- `for...of`/`forEach()` to iterate; `.forEach()` when the index is needed.
- `try...catch` for recoverable errors; omit the parameter when unused.
- Always the ES6 class syntax (no constructor functions).
- `if(x)`/`if(!x)`; add a comment when `==`/`!=` is used; ternary for a simple case; `?.`/`??` when relevant.
- UPPER_SNAKE_CASE for a truly immutable constant (config/enum); an ordinary local `const` does not need it.

## Not automated (decision pending)

- Grouping external/internal imports with a blank line: `eslint-plugin-import` (`import/order`) exists but was ruled out (core rules only). Reconsider if the need resurfaces.
- PascalCase for classes: `@typescript-eslint/naming-convention` exists but is a poor fit for pure JS. Decision pending.
