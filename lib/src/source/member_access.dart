/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

/// Finds where the expression around a name starts and ends.
library;

import 'package:ciach/src/source/dart_tokens.dart';

/// The name of a member and what it is read from: `a.b().x` for `x`.
extension MemberAccess on Token {
  /// The first token of the expression that ends with this name, such as `a` for
  /// `x` in `a.b(1).x`.
  Token get accessStart {
    var start = this;
    while (start.previous?.isAny(const {'.', '?.'}) ?? false) {
      final receiver = _operandEndingAt(start.previous!.previous);
      if (receiver == null) {
        break;
      }
      start = receiver;
    }
    return start;
  }
}

/// The first token of the name, the call or the bracket that ends with [last],
/// without what comes before a `.`: `b` for the `)` of `a.b(1)`.
Token? _operandEndingAt(Token? last) {
  var token = last;
  while (token != null) {
    if (token.lexeme == '!') {
      token = token.previous;
      continue;
    }
    if (!token.isClosing && token.lexeme != '>') {
      return token.kind == .symbol || token.isAny(_keywords) ? null : token;
    }
    final open = token.partner;
    if (!_isAfterOperand(open?.previous)) {
      return open;
    }
    token = open?.previous;
  }
  return null;
}

/// Whether the bracket after [before] belongs to it, as in `f(1)`, `a[0]` and
/// `f()(1)`, unlike in `return (a)` and `if (a) (b).c`.
bool _isAfterOperand(Token? before) =>
    before != null &&
    (before.isWord && !before.isAny(_keywords) ||
        before.isAny(const {']', '>', '!'}) ||
        before.lexeme == ')' &&
            !(before.partner?.previous?.isAny(const {'if', 'for', 'while'}) ??
                false));

/// The keywords that can come before an expression in brackets.
const _keywords = {
  ...{'if', 'while', 'for', 'switch', 'return', 'case', 'when', 'in', 'is'},
  ...{'as', 'await', 'yield', 'throw', 'else', 'assert', 'catch', 'const'},
};
