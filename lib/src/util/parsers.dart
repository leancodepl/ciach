/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

/// What the grammars of ciach share. They are written with package:petitparser
/// and use only what its version 7.0 has, the newest one for Dart 3.10.
library;

import 'package:petitparser/petitparser.dart';

extension ParserExtensions<T> on Parser<T> {
  /// Returns what this parser reads at the start of [text], or `null` when
  /// [text] doesn't start with it.
  T? valueIn(String text) => switch (parse(text)) {
    Success(:final value) => value,
    _ => null,
  };
}

/// A letter, a digit, `_` or `$`: a character of a Dart identifier.
Parser<String> identifierPart() => wordOr(r'$');

/// A letter, a digit, `_` or one of [others].
Parser<String> wordOr(String others) =>
    [word(), anyOf(others)].toChoiceParser();

/// Returns the value of the string literal [source], such as `a` for `'a'` and
/// `r"a"`, or `null` when it has an escape or an interpolation, or isn't one.
String? stringLiteralValue(String source) => _stringLiteral.valueIn(source);

final _stringLiteral = [
  for (final quote in stringQuotes) ...[
    any()
        .starLazy(string(quote))
        .flatten()
        .skip(before: string('r$quote'), after: string(quote)),
    pattern(r'^\$')
        .starLazy(string(quote))
        .flatten()
        .skip(before: string(quote), after: string(quote)),
  ],
].toChoiceParser().end();

/// The quotes that a string literal can have, the longest first.
const stringQuotes = ["'''", '"""', "'", '"'];
