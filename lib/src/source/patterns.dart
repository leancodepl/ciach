/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

/// Finds the patterns in the tokens of a file.
library;

import 'package:ciach/src/source/dart_tokens.dart';
import 'package:ciach/src/util/extensions.dart';

/// Whether [token] is in a pattern, such as `case Status(index: 1)` or
/// `final Status(:index) = status`.
///
/// Also true for a few expressions that look like a pattern, such as the
/// arguments of a constant in one.
bool isInPattern(Token token) {
  for (Token? part = token; part != null; part = part.opener) {
    if (_startsInPattern(part)) {
      return true;
    }
    if (_isBody(part)) {
      return false;
    }
  }
  return false;
}

/// Whether [token] is both the name of a variable and that of the member that
/// it is read from, as in `Status(:index)` or `Status(:final index)`.
bool isShorthandInPattern(Token token) =>
    token.previousSiblings
        .takeWhile((before) => before.lexeme != ',')
        .lastOrNull
        ?.lexeme ==
    ':';

/// Whether [token] is the `{` of a type, a function or a statement, or the `${`
/// of a string, not that of a map.
bool _isBody(Token token) =>
    token.lexeme == r'${' ||
    token.lexeme == '{' &&
        (token.previous?.let(
              (previous) => previous.isWord
                  ? previous.lexeme != 'case'
                  : previous.isAny(const {')', '}', ';', '{', '=>'}),
            ) ??
            true);

/// Whether [token] is in a pattern that starts in the same brackets.
bool _startsInPattern(Token token) {
  // `(a: x) = record;` and `Status(index: x) = status;` assign to patterns.
  if (token.lexeme == '(' && token.partner?.next?.lexeme == '=') {
    return true;
  }
  for (final before in token.previousSiblings.skip(1)) {
    if (before.isAny(const {'case', 'var', 'final'})) {
      return true;
    }
    if (before.isAny(const {';', '=', '=>', ':', 'when', 'in', 'class'})) {
      return false;
    }
    if (before.lexeme == ',') {
      return _isSwitchExpression(token.opener);
    }
  }
  return _isSwitchExpression(token.opener);
}

/// Whether the arm of a `switch` expression, or the pattern of a `case`, starts
/// with [token].
bool startsPattern(Token token) =>
    token.previous?.lexeme == 'case' ||
    token.previous?.isAny(const {'{', ','}) == true &&
        _isSwitchExpression(token.opener);

/// Whether [body] is the `{` of `switch (value) { … }` used as an expression.
bool _isSwitchExpression(Token? body) =>
    body?.lexeme == '{' &&
    body?.previousSibling?.partner?.previous?.lexeme == 'switch' &&
    !(body?.next?.isAny(const {'case', 'default', '}'}) ?? true);
