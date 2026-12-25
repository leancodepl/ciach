/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

/// Dart source, read with the analyzer's parser. It tells what code looks
/// like, also before the analysis server starts and after it stops; only the
/// server tells what a name refers to.
library;

import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';

/// Returns [content] parsed as Dart. Code with syntax errors is parsed as far
/// as possible.
ParseStringResult parseDart(String content) => parseString(
  content: content,
  throwIfDiagnostics: false,
  // Before 13.1.0, the analyzer doesn't parse primary constructors, which
  // Dart 3.13 has, without the flag.
  featureSet: .latestLanguageVersion(flags: const ['primary-constructors']),
);

/// A comment and the offset at which it starts.
typedef CommentAt = ({int offset, String text});

/// Returns the `//` comments of the Dart source [content], doc comments
/// included, in order. Each one ends before its line break.
Iterable<CommentAt> lineCommentsIn(String content) sync* {
  Token? token = parseDart(content).unit.beginToken;
  while (token != null) {
    for (final comment in _commentsBefore(token)) {
      if (comment.type == .SINGLE_LINE_COMMENT) {
        yield (offset: comment.offset, text: comment.lexeme);
      }
    }
    // The token after the end of the file is that token itself.
    token = token.isEof ? null : token.next;
  }
}

/// Returns the texts of the comments before the first token of the Dart
/// source [content].
Iterable<String> headerCommentsIn(String content) => _commentsBefore(
  parseDart(content).unit.beginToken,
).map((comment) => comment.lexeme);

Iterable<Token> _commentsBefore(Token token) sync* {
  Token? comment = token.precedingComments;
  while (comment != null) {
    yield comment;
    comment = comment.next;
  }
}

extension SyntaxAt on CompilationUnit {
  /// The token that starts at [offset].
  Token? tokenAt(int offset) => tokensBetween(offset, offset + 1).firstOrNull;

  /// The tokens that start at or after [start] and before [end], without
  /// comments.
  Iterable<Token> tokensBetween(int start, int end) sync* {
    Token? token = nodeCovering(offset: start)?.beginToken ?? beginToken;
    while (token != null && !token.isEof && token.offset < end) {
      if (token.offset >= start) {
        yield token;
      }
      token = token.next;
    }
  }
}
