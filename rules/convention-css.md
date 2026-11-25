---
paths:
  - "**/*.css"
---

# CSS code convention

These rules apply to code that is written or modified. Existing file: follow its style. The project's CLAUDE.md takes precedence, security baseline included.

## Syntax

- Always write CSS supported by Chrome, Edge, Firefox and Safari.
- Always target a class, never an ID nor a bare tag selector outside the project's base stylesheet.
- Always keep specificity low: at most three selector levels, `:where()` to neutralize a prefix.
- Never use `!important`, except to override a library's inline style, and comment it.
- Always name classes in `snake_case` or `kebab-case` depending on the file, prefixed by the module.
- Always declare a reused value as a custom property on `:root`, prefixed by the module (`--cart-border-color`).

## Accessibility (WCAG)

- Always ensure a contrast ratio of 4.5:1 for text and 3:1 for large text and interface components.
- Never remove focus (`outline: none`) without replacing it with an equally visible `:focus-visible` style.
- Always express text sizes in `rem` or `em`: text must stay readable when zoomed to 200%.
- Never convey information through color alone nor through a pseudo-element's `content`.
- Screen-reader-only text: always a visually-hidden class (`.visually-hidden`), never `display: none`.
- Always disable animations and transitions under `@media (prefers-reduced-motion: reduce)`.
