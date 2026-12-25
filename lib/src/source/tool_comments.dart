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

/// Whether [comment] applies to the next line only: an analyzer
/// `// ignore:`, a custom_lint `// expect_lint:` or a spell checker's
/// `// cspell:disable-next-line`.
bool isNextLineDirective(String comment) =>
    _nextLineDirective.hasMatch(comment);

final _nextLineDirective = RegExp(
  r'^//\s*(ignore:|expect_lint:|(cspell|spell-checker):\s*disable-next-line)',
  caseSensitive: false,
);

/// A comment another tool reads, such as `// coverage:ignore-start`,
/// `// ciach:ignore-end` or `// dart format off`. It may pair with a comment
/// elsewhere in the file.
bool isToolDirective(String comment) => _toolDirective.hasMatch(comment);

final _toolDirective = RegExp(r'^//\s*([\w.-]+:\S|dart format\b)');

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
      if (!_commentText.hasMatch(text)) {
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

  /// [opening] and [closing] are patterns for the comments, when a tool reads
  /// them in another way than `//` and the text.
  RangeComments._({
    required this.start,
    required this.end,
    String? opening,
    String? closing,
  }) : _opening = RegExp(
         '(?:${opening ?? RegExp.escape(start)})(?![\\w-])',
         caseSensitive: false,
       ),
       _openingComment = RegExp(
         '^//\\s*(?:${opening ?? RegExp.escape(start)})\\s*\$',
         caseSensitive: false,
       ),
       _closingComment = RegExp(
         '^(?:${closing ?? '//\\s*${RegExp.escape(end)}'})\\s*\$',
       );

  /// The pairs of the coverage tool, the formatter and the spell checker.
  static final builtIn = <RangeComments>[
    ._(start: 'coverage:ignore-start', end: 'coverage:ignore-end'),
    ._(
      start: 'dart format off',
      end: 'dart format on',
      closing: '// dart format on',
    ),
    ._(
      start: 'cspell:disable',
      end: 'cspell:enable',
      opening: r'(?:c?spell|spell-?checker)::?\s*disable',
      closing: r'//\s*(?:[cC]?[sS]pell|[sS]pell-?[cC]hecker)::?\s*enable',
    ),
  ];

  static final _commentText = RegExp(r'^(?!//)\S(?:.*\S)?$');

  /// The text of the opening comment, without the `//`.
  final String start;

  /// The text of the closing comment, without the `//`.
  final String end;

  final RegExp _opening;
  final RegExp _openingComment;
  final RegExp _closingComment;

  /// Whether [line] may open a range, wherever the marker is in it. Errs
  /// toward yes: a range that is missed here leaves its closing comment to be
  /// paired with a later opening one, and removed with it.
  bool opensIn(String line) => _opening.hasMatch(line);

  /// Whether [comment] holds nothing but the opening marker.
  bool isOpening(String comment) => _openingComment.hasMatch(comment);

  /// Whether [comment] holds nothing but the closing marker.
  bool isClosing(String comment) => _closingComment.hasMatch(comment);

  @override
  String toString() => '`// $start` to `// $end`';
}
