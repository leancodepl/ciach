/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

/// Reads the text and the tokens of an AST node, for the code that a fix
/// writes.
library;

import 'package:analyzer/dart/ast/ast.dart';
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
