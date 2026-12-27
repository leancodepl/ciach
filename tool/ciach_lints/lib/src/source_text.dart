/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

/// Reads the text and the tokens of an AST node, for the code that a fix
/// writes.
library;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/precedence.dart';
import 'package:analyzer/dart/ast/token.dart';

/// Returns the source of [node] in [content], the file's text.
String sourceOf(AstNode node, String content) =>
    content.substring(node.offset, node.end);

/// Returns the tokens from [first] to [last], both included.
Iterable<Token> tokensFrom(Token first, Token last) sync* {
  for (
    Token? token = first;
    token != null && token != last.next;
    token = token.next
  ) {
    yield token;
  }
}

/// Whether a comment stands before a token after [first], up to [last]. A
/// fix that replaces the code from [first] to [last] would delete it.
bool containsComments(Token first, Token last) => tokensFrom(
  first,
  last,
).skip(1).any((token) => token.precedingComments != null);

/// Returns the interpolation `${e}` whose expression is all of [node] when
/// `$x` can replace it, because the text after it doesn't start with a letter,
/// a digit or `_`. The fixed code then has no braces that
/// `unnecessary_brace_in_string_interps` would flag.
InterpolationExpression? bracedInterpolationOf(Expression node) {
  if (node.parent case final InterpolationExpression interpolation) {
    final string = interpolation.parent! as StringInterpolation;
    final next = string.elements.elementAtOrNull(
      string.elements.indexOf(interpolation) + 1,
    );
    if (next case InterpolationString(:final value)
        when !value.startsWith(RegExp(r'\w'))) {
      return interpolation;
    }
  }
  return null;
}

/// Returns [source], the source of [node], in parentheses when a selector
/// such as `.y` after it would apply to only a part of [node].
String asReceiver(Expression node, String source) =>
    node.precedence < Precedence.postfix ? '($source)' : source;
