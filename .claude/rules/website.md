---
paths:
  - "website/**"
---

# Website

`website/` is a Jaspr package of its own. Its `dart test` renders the
committed assets again and compares them.

- Keep a component's styles next to it as Jaspr `@css`, and make repeated
  pieces (buttons, cards, pills) components.
- When a typed `Styles` parameter has no constructor for a value, pass
  `.expression()`, as in `maxWidth: const .expression('none')`.
