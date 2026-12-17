---
paths:
  - "**/*.dart"
---

# Dart code

The lints enforce most of the style, and each lint's fix writes the form that
it wants. These rules cover what they can't check.

## Idioms

- Return a result; never fill a list that the caller passes in, or replace
  its elements. A function that only builds a collection is `sync*`, or an
  expression body with a collection literal that uses `for`, `if` and
  `?key:`. A plain filter is `where(f)`, with `.toSet()` or `.toList()` when
  needed. Never turn a collection literal into an imperative loop unless
  asked; when a literal gets busy, give its predicate a named local.
- Keep an `Iterable` lazy when it is read once or in part, and use a `Set`
  when duplicates mean nothing.
- Prefer collection methods (`where`, `firstWhereOrNull`) to loops with early
  returns, `min` and `max` to hand-written ternaries, and `package:collection`
  equalities to comparison loops. Write `map[key] ??= value` for a value that
  you already have, and memoize with `CachedMap`.
- A type that has its own name and meaning, such as `QualifiedMember`, is a
  class, not a record typedef. A record that a function returns or yields has
  named fields. Never model data as a preformatted string whose format a
  comment describes, or as parallel lists indexed by an int.
- Pass typed values, such as a `ClassName`, through an API, and turn them
  into strings only where they are printed. Group related constants in an
  enum.
- When a function that adds to its input can have nothing to add, return
  `null` and let the caller write `?? refs`, instead of returning the input
  for the caller to compare with `identical`.
- In a function type, name every parameter or none.
- Order branches so that each one returns before any work that it doesn't
  need.
- Declare a value inside the `try` that produces it, as `final`. Catch the
  exception that the call throws (`LspRequestException`,
  `FileSystemException`). A catch-all `on Object` turns a crash into quietly
  worse results, so use one only to wrap and rethrow, to report a crash at the
  top of `main`, or for best-effort cleanup with a comment.
- Inline a local or a helper that is used once when its name adds nothing;
  keep one whose name says what a step does. Give a regex named groups, and
  return names and offsets rather than a `RegExpMatch`.
- Give an asynchronous step a named method instead of a closure that is
  called where it is written: `_pending[path] ??= _requestTokens(client,
  path)`, not `_pending[path] ??= () async { … }()`.

## Patterns

- Branch on several values with one switch over a record, such as
  `switch ((key, value))` in `lib/src/cli/removed_options.dart`, not with `if`
  conditions that repeat the same null checks.
- A function that picks a result by the shape of a value is a switch
  expression, without if/return chains or nested conditional expressions.
  Read JSON and YAML with a switch over map patterns.
- Use the simplest pattern that does the job:
  `if (symbol.children case final children? when …)` rather than an object
  pattern that destructures fields that are read once. A record, list or map
  pattern never matches `null`, so it needs no `?`.
- Bind and test in one step, the binding first: `case final count && > 0`,
  not `case (!= unknownPackage && final path)?`. Capture a field under its own
  name, also when the pattern gives it a type:
  `:final ExecutableFragment? declaredFragment`. Use the promoted variable
  rather than binding a second name for it.
- Merge nested `if`s into one if-case with a `when` guard.

## Null

- Read as much as possible before a `let`, in the null-aware chain:
  `x?.y.let(f)`, not `x?.let((it) => f(it.y))`.
- To use a nullable value in a block or a collection literal, write
  `if (x != null)` when the check promotes `x`, and `if (a.x case final x?)`
  otherwise.
- Put the fallback of a null-aware chain last: `x?.isNotEmpty ?? false`, not
  `(x ?? '').isNotEmpty`. In an expression, use `?.` rather than an explicit
  null check. Write `x!` only where the code already guarantees the value.

## Dot shorthands

`prefer_dot_shorthand` asks for a shorthand wherever the context type allows
one. Beyond it:

- Don't add a type argument only to give a shorthand its context:
  `?.let((member) => .new(…))`, not `?.let<Location>((member) => .new(…))`.
  When the expression ends an `async` function, where `let` infers a
  `FutureOr`, move the synchronous part into a function of its own.
- Annotation arguments keep the type name, as in
  `@Timeout(Duration(minutes: 5))`: `package:test` evaluates them with an
  evaluator of its own that knows no shorthands.
- Give a top-level or static field a declared type when its initializer has a
  shorthand inside the arguments of another one, such as
  `const .new(.publicMembers, …)`. Dart 3.10, the SDK floor, can't resolve the
  inner shorthand while it infers the field's type. Don't name the inner class
  and ignore the lint instead.
