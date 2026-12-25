/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:analyzer/dart/ast/ast.dart' hide Directive;
import 'package:analyzer/dart/ast/doc_comment.dart' as doc show DocImport;
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:ciach/src/source/dart_syntax.dart';
import 'package:ciach/src/source/directives.dart';

/// A `@docImport` in a doc comment.
final class DocImport {
  DocImport._(this._comment, doc.DocImport import)
    : directive = .new(import.import),
      _line = _comment.tokens.indexWhere(
        (line) => line.offset <= import.offset && import.offset < line.end,
      );

  /// The doc imports of the file with [content]. Offsets index [content].
  static List<DocImport> allIn(String content) {
    if (!content.contains('@docImport')) {
      return const [];
    }
    final comments = _DocComments();
    parseDart(content).unit.accept(comments);
    return [
      for (final comment in comments.found)
        for (final import in comment.docImports) ._(comment, import),
    ];
  }

  final Comment _comment;

  /// The index in the tokens of [_comment] of the one with this import. Each
  /// `///` line is a token, and a `/** */` comment is one as a whole.
  final int _line;

  /// The `import` that it stands for.
  final Directive directive;

  /// Whether its line is a `///` comment with nothing else in it.
  bool get isWholeLine {
    final Token(:lexeme, :offset) = _comment.tokens[_line];
    return lexeme.startsWith('///') &&
        lexeme.endsWith(';') &&
        directive.end == offset + lexeme.length;
  }

  /// The code to remove with this doc import: its line, and a blank `///` line
  /// next to it that would start or end the comment, or follow another blank
  /// one. It also has a `library;` that is left without a doc comment.
  ({int start, int end}) get removedCode {
    final lines = _comment.tokens;
    bool isTextAt(int i) => i < lines.length && lines[i].lexeme.trim() != '///';
    bool isBlankAt(int i) => i >= 0 && i < lines.length && !isTextAt(i);

    final first = isBlankAt(_line - 1) && !isTextAt(_line + 1)
        ? _line - 1
        : _line;
    final last = first == 0 && isBlankAt(_line + 1) ? _line + 1 : _line;
    return (
      start: lines[first].offset,
      end: switch (_comment.parent) {
        LibraryDirective(name: null, metadata: [], :final end)
            when first == 0 && last == lines.length - 1 =>
          end,
        _ => lines[last].end,
      },
    );
  }
}

final class _DocComments extends RecursiveAstVisitor<void> {
  final found = <Comment>[];

  @override
  void visitComment(Comment node) => found.add(node);
}
