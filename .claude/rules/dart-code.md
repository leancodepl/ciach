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
  `?key:`. Never turn a collection literal into an imperative loop unless
  asked; when a literal gets busy, give its predicate a named local.
- Keep an `Iterable` lazy when it is read once or in part, and use a `Set`
  when duplicates mean nothing.
- Prefer `package:collection` equalities to comparison loops, and memoize with
  `CachedMap`.
- A type that has its own name and meaning, such as `QualifiedMember`, is a
  class, not a record typedef. Never model data as a preformatted string
  whose format a comment describes, or as parallel lists indexed by an int.
- Name the fields of a record type unless the types alone say what they hold.
- Give a record a name in a typedef when its fields together mean something
  that the field names don't say, such as `ProbedMembers` for the members that
  a lookup found used and the rest, or when several signatures repeat it. How
  long the type is doesn't matter.
- Pass typed values, such as a `ClassName`, through an API, and turn them
  into strings only where they are printed. Group related constants in an
  enum.
- When code needs the length of a known string, name the string and use its
  `length`: `message.length + separator.length`, not `message.length + 2`.
- When a function that adds to its input can have nothing to add, return
  `null` and let the caller write `?? refs`, instead of returning the input
  for the caller to compare with `identical`.
- Order branches so that each one returns before any work that it doesn't
  need.
- Catch the exception that the call throws (`LspRequestException`,
  `FileSystemException`).
- Inline a local or a helper that is used once when its name adds nothing;
  keep one whose name says what a step does. Don't copy a field into a local
  when nothing needs the null promotion that the copy allows. Return names and
  offsets from a regex match rather than a `RegExpMatch`.

## Patterns

- Branch on several values with one switch over a record, such as
  `switch ((key, value))` in `lib/src/cli/removed_options.dart`, not with `if`
  conditions that repeat the same null checks.
- A function that picks a result by the shape of a value is a switch
  expression, without if/return chains or nested conditional expressions.
  Read JSON and YAML with a switch over map patterns.
- Use the simplest pattern that does the job:
  `if (symbol.children case final children? when …)` rather than an object
  pattern that destructures fields that are read once.
- In a pattern over neighboring tokens, write the fields in source order:
  `previous` before `lexeme`, and `next` after it, so that
  `Token(previous: Token(lexeme: 'this'), lexeme: '.')` reads like `this.`.
- Match a constant in the pattern, as in `Token(lexeme: 'super')`, rather than
  binding the field and comparing it in the body.
- Use the promoted variable rather than binding a second name for it.
- Merge nested `if`s into one if-case with a `when` guard.

## Null

- To use a nullable value in a block or a collection literal, write
  `if (x != null)` when the check promotes `x`, and `if (a.x case final x?)`
  otherwise.
- In an expression, use `?.` rather than an explicit null check. Write `x!`
  only where the code already guarantees the value.

## Dot shorthands

`prefer_dot_shorthand` asks for a shorthand wherever the context type allows
one. Beyond it:

- When a `let` whose function returns a shorthand ends an `async` function,
  where `let` infers a `FutureOr`, move the synchronous part into a function
  of its own instead of giving `let` a type argument.
- Annotation arguments keep the type name, as in
  `@Timeout(Duration(minutes: 5))`: `package:test` evaluates them with an
  evaluator of its own that knows no shorthands.
- Give a top-level or static field a declared type when its initializer has a
  shorthand inside the arguments of another one, such as
  `const .new(.publicMembers, …)`. Dart 3.10, the SDK floor, can't resolve the
  inner shorthand while it infers the field's type. Don't name the inner class
  and ignore the lint instead.
