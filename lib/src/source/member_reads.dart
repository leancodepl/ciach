/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:ciach/src/source/dart_tokens.dart';
import 'package:ciach/src/source/patterns.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location, Position;

/// Finds what code reads a member of: the value before a `.`, or the value that
/// a pattern matches.
extension MemberReads on SourceIndex {
  /// Returns the end of the expression whose member the name at [ref] reads,
  /// such as the end of `a.b` for `c` in `a.b.c` or `a.b?.c`, or `null` when
  /// nothing comes before the name.
  Position? receiverEndOf(Location ref) {
    final name = tokenAtRef(ref);
    final dot = name?.previous;
    if (dot == null ||
        !dot.isAny(const {'.', '?.', '..', '?..'}) ||
        name?.next?.afterTypeArguments?.lexeme == '(') {
      return null;
    }
    // `a..b..c` reads `c` from `a`.
    final receiver = dot.isAny(const {'..', '?..'})
        ? _firstCascadeOf(dot).previous
        : dot.previous;
    return receiver == null || !_endsExpression(receiver)
        ? null
        : positionOf(SourceIndex.pathOf(ref.uri), receiver.end);
  }

  /// Whether [ref] is in a field of an object or record pattern, such as
  /// `index: 1` in `Status(index: 1)`. Also true when the syntax of its file is
  /// unknown.
  bool isInPatternField(Location ref) =>
      tokenAtRef(ref)?.opener?.let(isInPattern) ?? hasUnknownSyntax(ref);

  /// Returns the position of each [name] before the `:` of a pattern field in
  /// the file at [path], as in `Status(index: 1)`.
  Iterable<Position> patternFieldsNamed(String name, String path) =>
      tokens(path).all
          .where(
            (token) =>
                token.lexeme == name &&
                token.next?.lexeme == ':' &&
                token.opener?.lexeme == '(' &&
                token.previous!.isAny(const {'(', ','}) &&
                isInPattern(token.opener!),
          )
          .map((token) => positionOf(path, token.offset));
}

/// The first `..` of the cascade that [dots] is in.
Token _firstCascadeOf(Token dots) => dots.previousSiblings
    .takeWhile((token) => !token.isAny(const {';', ',', '=>', ':', 'return'}))
    .lastWhere((token) => token.isAny(const {'..', '?..'}));

/// Whether an expression can end with [token], unlike with the `=` before the
/// dot shorthand in `a = .b`.
bool _endsExpression(Token token) =>
    token.isClosing ||
    token.isAny(const {'>', '!'}) ||
    token.kind != .symbol &&
        !token.isAny(const {'return', 'case', 'in', 'when', 'const', 'await'});
