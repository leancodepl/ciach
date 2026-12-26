/*
 * AI-Provenance:
 *   model: claude-opus-4-8
 *   harness: Claude Code
 *   plugins:
 *     - lean-ai-provenance
 *   skills:
 *     - mark-ai-provenance
 */

/// The `//` comments that tools other than the compiler read.
library;

import 'package:ciach/src/util/parsers.dart';
import 'package:petitparser/petitparser.dart';

/// Whether [comment] applies to the next line only: an analyzer
/// `// ignore:`, a custom_lint `// expect_lint:` or a spell checker's
/// `// cspell:disable-next-line`.
bool isNextLineDirective(String comment) => _nextLineDirective.accept(comment);

final _nextLineDirective =
    _slashes &
    [
      string('ignore:', ignoreCase: true),
      string('expect_lint:', ignoreCase: true),
      [
            string('cspell:', ignoreCase: true),
            string('spell-checker:', ignoreCase: true),
          ].toChoiceParser() &
          whitespace().star() &
          string('disable-next-line', ignoreCase: true),
    ].toChoiceParser();

/// A comment another tool reads, such as `// coverage:ignore-start`,
/// `// ciach:ignore-end` or `// dart format off`. It may pair with a comment
/// elsewhere in the file.
bool isToolDirective(String comment) => _toolDirective.accept(comment);

final _toolDirective =
    _slashes &
    [
      wordOr('.-').plus() & char(':') & whitespace().neg(),
      string('dart format') & word().not(),
    ].toChoiceParser();

/// The `//` of a comment and the whitespace after it.
final _slashes = string('//') & whitespace().star();

/// The two comments that open and close a range of code for a tool, such as
/// `// coverage:ignore-start` and `// coverage:ignore-end`.
final class RangeComments {
  /// Creates a pair from the text of its comments, without the `//`.
  ///
  /// Throws a [FormatException] if [start] or [end] is empty, starts with
  /// `//`, has whitespace around it or a line break in it, or if they are the
  /// same.
  factory RangeComments({required String start, required String end}) {
    for (final text in [start, end]) {
      if (text.isEmpty ||
          text != text.trim() ||
          text.startsWith('//') ||
          text.contains(newline().toPattern())) {
        throw FormatException(
          "'$text' is not the text of a comment; write it on one line without `//`, such as 'my-tool:off'.",
        );
      }
    }
    if (start == end) {
      throw FormatException("`start` and `end` are both '$start'.");
    }
    return ._(start: start, end: end);
  }

  /// [opening] reads the text of the opening comment, and [closing] the whole
  /// closing comment, when a tool reads them in another way than `//` and the
  /// text.
  RangeComments._({
    required this.start,
    required this.end,
    Parser<void>? opening,
    Parser<void>? closing,
  }) : _opening = opening ?? string(start, ignoreCase: true),
       _closing = closing ?? _slashes & string(end);

  /// The pairs of the coverage tool, the formatter and the spell checker.
  static final builtIn = <RangeComments>[
    ._(start: 'coverage:ignore-start', end: 'coverage:ignore-end'),
    ._(
      start: 'dart format off',
      end: 'dart format on',
      closing: string('// dart format on'),
    ),
    ._(
      start: 'cspell:disable',
      end: 'cspell:enable',
      opening:
          _spellChecker(ignoreCase: true) & string('disable', ignoreCase: true),
      closing: _slashes & _spellChecker(ignoreCase: false) & string('enable'),
    ),
  ];

  /// What a spell checker's comment starts with, such as `cspell:` or
  /// `spell-checker::`. Without [ignoreCase], only the first letter of a word
  /// can have either case, as in `spellChecker:`.
  static Parser<void> _spellChecker({required bool ignoreCase}) {
    Parser<void> named(String name) =>
        char(name[0], ignoreCase: true) &
        string(name.substring(1), ignoreCase: ignoreCase);
    return [
          named('spell') & char('-').optional() & named('checker'),
          char('c', ignoreCase: true).optional() & named('spell'),
        ].toChoiceParser() &
        char(':').repeat(1, 2) &
        whitespace().star();
  }

  /// The text of the opening comment, without the `//`.
  final String start;

  /// The text of the closing comment, without the `//`.
  final String end;

  final Parser<void> _opening;
  final Parser<void> _closing;

  late final _openingAnywhere = (_opening & wordOr('-').not()).toPattern();
  late final _openingComment = (_slashes & _opening & whitespace().star())
      .end();
  late final _closingComment = (_closing & whitespace().star()).end();

  /// Whether [line] may open a range, wherever the marker is in it. Errs
  /// toward yes: a range that is missed here leaves its closing comment to be
  /// paired with a later opening one, and removed with it.
  bool opensIn(String line) => line.contains(_openingAnywhere);

  /// Whether [comment] holds nothing but the opening marker.
  bool isOpening(String comment) => _openingComment.accept(comment);

  /// Whether [comment] holds nothing but the closing marker.
  bool isClosing(String comment) => _closingComment.accept(comment);

  @override
  String toString() => '`// $start` to `// $end`';
}
