/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:analyzer/dart/ast/ast.dart';

/// A piece of a string literal: one character of its value, an escape kept
/// as written, or an interpolation.
sealed class StringPiece();

/// A character of the value, such as `'` for the escape `\'`.
final class CharPiece(final String char) extends StringPiece;

/// An escape that stays as written, such as `\n` or `\u{1F600}`.
final class EscapePiece(final String source) extends StringPiece;

/// An interpolation, with the [name] of a `$name` one that has no braces.
final class InterpolationPiece(final String source, final String? name)
    extends StringPiece;

/// The pieces of [string]: for a raw one, each character of its value.
List<StringPiece> stringPiecesOf(SingleStringLiteral string, String content) =>
    switch (string) {
      SingleStringLiteral(
        isRaw: true,
        :final contentsOffset,
        :final contentsEnd,
      ) =>
        [
          for (final char
              in content.substring(contentsOffset, contentsEnd).split(''))
            CharPiece(char),
        ],
      SimpleStringLiteral(:final contentsOffset, :final contentsEnd) => _scan(
        content.substring(contentsOffset, contentsEnd),
      ),
      StringInterpolation(:final elements) => [
        for (final element in elements)
          ...switch (element) {
            InterpolationString(:final contentsOffset, :final contentsEnd) =>
              _scan(content.substring(contentsOffset, contentsEnd)),
            InterpolationExpression(
              :final offset,
              :final end,
              :final expression,
              rightBracket: null,
            ) =>
              [
                InterpolationPiece(
                  content.substring(offset, end),
                  expression.toSource(),
                ),
              ],
            InterpolationExpression(:final offset, :final end) => [
              InterpolationPiece(content.substring(offset, end), null),
            ],
          },
      ],
    };

/// Splits literal [text], with its escapes as written, into pieces. An
/// escaped quote, backslash or `$` is a [CharPiece]; other escapes are
/// [EscapePiece]s.
List<StringPiece> _scan(String text) {
  final pieces = <StringPiece>[];
  var index = 0;
  while (index < text.length) {
    if (text[index] == r'\' && index + 1 < text.length) {
      final end = _escapeEnd(text, index);
      pieces.add(switch (text[index + 1]) {
        "'" || '"' || r'\' || r'$' => CharPiece(text[index + 1]),
        _ => EscapePiece(text.substring(index, end)),
      });
      index = end;
    } else {
      pieces.add(CharPiece(text[index]));
      index += 1;
    }
  }
  return pieces;
}

/// The end of the escape that starts at [start] in [text]: `\xHH`, `\uHHHH`
/// and `\u{H…}` span several characters, the rest two.
int _escapeEnd(String text, int start) => switch (text[start + 1]) {
  'x' => start + 4,
  'u' when text.startsWith('{', start + 2) => text.indexOf('}', start) + 1,
  'u' => start + 6,
  _ => start + 2,
};
