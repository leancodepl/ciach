/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:ciach/src/remove/text_spans.dart';
import 'package:ciach/src/source/comment_stripping.dart';
import 'package:ciach/src/source/directives.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:collection/collection.dart';

/// A `@docImport` line in a doc comment.
final class DocImport {
  const DocImport._({
    required this.directive,
    required this.isWholeLine,
    required this.start,
    required this.end,
  });

  /// The doc imports of the file with [content]. Offsets index [content].
  static List<DocImport> allIn(String content) {
    final matches = _docImport.allMatches(content).toList();
    if (matches.isEmpty) {
      return const [];
    }
    final code = stripComments(content);
    return [
      for (final match in matches)
        // A string can hold the same text.
        if (code.substring(match.start, match.end).trim().isEmpty)
          ?_parse(match),
    ];
  }

  static DocImport? _parse(RegExpMatch match) {
    final text = match.namedGroup('import')!.trimRight();
    return Directive.ofDocImport(text)?.let(
      (directive) => ._(
        directive: directive,
        // Only the `;` is not in the body.
        isWholeLine:
            match.namedGroup('marker') == '///' &&
            directive.body.length == text.length - 1,
        start: match.start,
        end: match.end,
      ),
    );
  }

  /// The `import` that it stands for. Its offsets don't index the file.
  final Directive directive;

  /// Whether its line is a `///` comment with nothing else in it.
  final bool isWholeLine;

  /// Where its line starts.
  final int start;

  final int end;

  /// Returns [content] without the line of this doc import. A blank `///` line
  /// next to it is removed too when it would start or end the comment, or
  /// follow another blank one. A `library;` that is left without a doc comment
  /// is also removed.
  String removeFrom(String content) {
    final before = content.substring(0, start).split('\n')..removeLast();
    final after = content.substring(consumeLineEnd(content, end)).split('\n');
    if ((_docText(after.first)?.isEmpty ?? true) &&
        _isBlankDoc(before.lastOrNull)) {
      before.removeLast();
    }
    if (_docText(before.lastOrNull) == null && _isBlankDoc(after.first)) {
      after.removeAt(0);
    }
    final head = [...before, ''].join('\n');
    final updated = '$head${after.join('\n')}';
    if (Directive.allIn(updated).firstOrNull
        case Directive(
          keyword: 'library',
          body: '',
          isAnnotated: false,
          start: final libraryStart,
          end: final libraryEnd,
        )
        when libraryStart >= head.length &&
            !_hasDocComment(updated.substring(0, libraryStart))) {
      return updated.replaceRange(
        libraryStart,
        consumeLineEnd(updated, libraryEnd),
        '',
      );
    }
    return updated;
  }
}

final _docImport = RegExp(
  r'^[ \t]*(?<marker>///|/\*\*|\*)?[ \t]*@docImport[ \t]+(?<import>.*)$',
  multiLine: true,
);

bool _hasDocComment(String code) =>
    code.contains('///') || code.contains('/**');

bool _isBlankDoc(String? line) => _docText(line) == '';

/// The text of a `///` line, or `null` when [line] is not one.
String? _docText(String? line) => switch (line?.trim()) {
  final line? when line.startsWith('///') => line.substring(3).trim(),
  _ => null,
};
