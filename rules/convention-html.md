---
paths:
  - "**/*.html"
  - "**/*.vue"
  - "**/*.tpl.php"
---

# HTML code convention

These rules apply to code that is written or modified. Existing file: follow its style. The project's CLAUDE.md takes precedence, security baseline included.

## Escaping

- Always escape data according to its insertion context (text, attribute, URL).
- `.vue`: never use `v-html` on user-entered data.
- Never inject data into an event attribute (`onclick`) or a `<script>` block: pass it through a `data-*` attribute.
- Translated project: never hardcode displayed text, always use a translated message.

## Structure

- Always write semantic HTML 5: `<button>` for an action, `<a href>` for navigation, never a clickable `<div>` or `<span>`.
- Always respect the heading hierarchy, with no skipped level.
- Existing layout table: always `role="presentation"`; data table: always `<caption>` and `<th scope>`.
- Always a unique ID within the page: suffix with the object's identifier inside a loop (`id="detail{{ record.id }}"`).

## Forms

- Always associate a `<label for>` with each field; without a visible label, use a `<label class="visually-hidden">`.
- Always group related radio buttons and checkboxes in a `<fieldset>` with a `<legend>`.
- Always mark a required field in its label and with `required`.

## Images and icons

- Always an `alt` on `<img>`: empty (`alt=""`) if decorative, otherwise the translated message describing the information.
- Decorative icon: always `aria-hidden="true"` (`<i class="fa fa-print" aria-hidden="true"></i>`).
- Button or link reduced to an icon: always a `.visually-hidden` text or an `aria-label`.

## Style

- No `style` attribute: always a CSS class (see `convention-css.md`).
- Never use an ID as a style selector.
