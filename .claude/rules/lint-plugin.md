---
paths:
  - "tool/ciach_lints/**"
---

# The lint plugin

- Name a lint after what it flags, `avoid_negated_iterable_predicates`, or
  after the form that its fix writes, `prefer_let`. That form covers every
  rewrite of the fix: `prefer_indexed_loop` was rejected because its fix also
  writes plain `for-in` loops. A name doesn't list cases:
  `prefer_none_and_where_not` named two of the five methods that the lint
  suggests.
- A lint's message and fix title say what the fix will do to the flagged code,
  and show the replacement.
- The fix produces the shortest idiomatic form: `s?.length` before
  `s?.let(…)`, and `final x = …` without the type when the value gives `x`
  the same type. It makes every rewrite that running it again would make, so
  that it leaves nothing for the lint to flag, and its tests check that the
  fixed code compiles with no diagnostics.
- A fix never changes what the code does. When a new case would need a proof
  that a rewrite keeps the behavior, such as the order in which switch arms
  match, keep to the cases that are safe without the proof, and ask before
  building it.
