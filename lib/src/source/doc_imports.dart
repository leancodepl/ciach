/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:ciach/src/source/dart_tokens.dart';
import 'package:ciach/src/source/directives.dart';
import 'package:petitparser/petitparser.dart' hide Token;

/// A `@docImport` in a doc comment.
final class DocImport {
  DocImport._(this._comment, this._line, this.directive);

  /// The doc imports of the file with [content]. Offsets index [content].
  static List<DocImport> allIn(String content) {
    if (!content.contains(_tag)) {
      return const [];
    }
    final tokens = DartTokens.of(content);
    return [
      for (final (comments, token) in [
        for (final token in tokens.all) (token.comments, token),
        (tokens.trailingComments, null),
      ])
        ..._importsIn(content, (
          lines: comments.where(_isDocComment).toList(),
          token: token,
        )),
    ];
  }

  static Iterable<DocImport> _importsIn(
    String content,
    _DocComment comment,
  ) sync* {
    for (final (i, (:offset, :text)) in comment.lines.indexed) {
      for (final tagEnd in _tagEnds.parse(text).value.nonNulls) {
        // The text after the tag reads like an `import`: `'a.dart' as a;`.
        final start = offset + tagEnd - 'import'.length;
        final directive = Directive.amongTokens(
          .of(
            content
                .replaceRange(offset + text.length, null, '')
                .replaceRange(start, offset + tagEnd, 'import'),
            start: start,
          ),
        ).firstOrNull;
        if (directive != null) {
          yield ._(comment, i, directive);
        }
      }
    }
  }

  final _DocComment _comment;

  /// The index in the lines of [_comment] of the one with this import. A
  /// `/** */` comment is one line as a whole.
  final int _line;

  /// The `import` that it stands for.
  final Directive directive;

  /// Whether its line is a `///` comment with nothing else in it.
  bool get isWholeLine {
    final (:offset, :text) = _comment.lines[_line];
    return text.startsWith('///') &&
        text.endsWith(';') &&
        directive.end == offset + text.length;
  }

  /// The code to remove with this doc import: its line, and a blank `///` line
  /// next to it that would start or end the comment, or follow another blank
  /// one. It also has a `library;` that is left without a doc comment.
  ({int start, int end}) get removedCode {
    final (:lines, :token) = _comment;
    bool isTextAt(int i) => i < lines.length && lines[i].text.trim() != '///';
    bool isBlankAt(int i) => i >= 0 && i < lines.length && !isTextAt(i);
    final first = isBlankAt(_line - 1) && !isTextAt(_line + 1)
        ? _line - 1
        : _line;
    final last = first == 0 && isBlankAt(_line + 1) ? _line + 1 : _line;
    return (
      start: lines[first].offset,
      end: switch (token) {
        Token(lexeme: 'library', next: Token(lexeme: ';', :final end))
            when first == 0 && last == lines.length - 1 =>
          end,
        _ => lines[last].offset + lines[last].text.length,
      },
    );
  }
}

/// A doc comment and the token after it. Each `///` line is one of its lines.
typedef _DocComment = ({List<CommentAt> lines, Token? token});

bool _isDocComment(CommentAt comment) =>
    comment.text.startsWith('///') || comment.text.startsWith('/**');

const _tag = '@docImport';

/// Where each tag at the start of a line of a comment ends, with a `null` for
/// each line without one. Another place in a comment is text about it.
final _tagEnds = _tagEndsParser();

Parser<List<int?>> _tagEndsParser() {
  final blank = pattern(' \t').star();
  final marker = ['///', '/**', '*'].map(string).toChoiceParser();
  // `position` has no type in petitparser 7.0.
  return position()
      .cast<int>()
      .skip(before: (blank & marker).optional() & blank & string(_tag))
      .optional()
      .skip(after: pattern('^\n').star())
      .plusSeparated(char('\n'))
      .map((lines) => lines.elements);
}
