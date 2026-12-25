/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

/// Dart source, read with the analyzer's parser. It tells what code looks
/// like, also before the analysis server starts and after it stops; only the
/// server tells what a name refers to.
library;

import 'package:analyzer/dart/analysis/features.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:collection/collection.dart';

/// Returns [content] parsed as Dart. Code with syntax errors is parsed as far
/// as possible.
ParseStringResult parseDart(String content) {
  final latest = _parse(
    content,
    // Before 13.1.0, the analyzer doesn't parse primary constructors, which
    // Dart 3.13 has, without the flag.
    .latestLanguageVersion(flags: const ['primary-constructors']),
  );
  if (latest.errors.isEmpty) {
    return latest;
  }
  // The language version of a package can be older, and allow what is now an
  // error: `final` on a parameter, except in a primary constructor.
  final older = _parse(
    content,
    .fromEnableFlags2(sdkLanguageVersion: .new(3, 12, 0), flags: const []),
  );
  return older.errors.isEmpty ? older : latest;
}

ParseStringResult _parse(String content, FeatureSet features) => parseString(
  content: content,
  throwIfDiagnostics: false,
  featureSet: features,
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
  /// The smallest node around the character at [offset]. Without a length,
  /// `nodeCovering` prefers the node that ends at [offset].
  AstNode? nodeAt(int offset) => nodeCovering(offset: offset, length: 1);

  /// The token that starts at [offset].
  Token? tokenAt(int offset) => tokensBetween(offset, offset + 1).firstOrNull;

  /// The first token that starts at or after [offset], such as the `(` after
  /// the end of `f` in `f(1)`.
  Token? tokenFrom(int offset) => tokensBetween(offset, end).firstOrNull;

  /// The tokens that start at or after [start] and before [end], without
  /// comments.
  Iterable<Token> tokensBetween(int start, int end) sync* {
    var node = nodeAt(start);
    // A doc comment is the first token of its declaration, but the tokens of
    // the code don't follow it.
    while (node?.beginToken.type == .SINGLE_LINE_COMMENT ||
        node?.beginToken.type == .MULTI_LINE_COMMENT) {
      node = node?.parent;
    }
    Token? token = node?.beginToken ?? beginToken;
    while (token != null && !token.isEof && token.offset < end) {
      if (token.offset >= start) {
        yield token;
      }
      token = token.next;
    }
  }
}

/// The offset of the doc comment before [token], or of [token] itself when it
/// has none.
int offsetWithDocComment(Token token) =>
    _commentsBefore(
      token,
    ).firstWhereOrNull((comment) => comment.lexeme.startsWith('///'))?.offset ??
    token.offset;

/// The comments after the token [start] and before the token [end].
Iterable<Token> commentsBetween(Token start, Token end) sync* {
  var token = start;
  while (token != end) {
    token = token.next!;
    yield* _commentsBefore(token);
  }
}

/// The name of [argument], such as `tag` for `tag: 1`, or `null` for a
/// positional argument. The class of a named argument differs between the
/// supported versions of the analyzer, so this reads the tokens.
Token? labelOf(AstNode argument) => switch (argument.beginToken) {
  Token(next: Token(type: .COLON)) && final label => label,
  _ => null,
};
