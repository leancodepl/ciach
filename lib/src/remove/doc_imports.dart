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
    // The added `;` ends one that its line doesn't end.
    final source = 'import $text;';
    return Directive.allIn(source).firstOrNull?.let(
      (directive) => ._(
        directive: directive,
        isWholeLine:
            match.namedGroup('marker') == '///' &&
            directive.end == source.length - 1,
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

  /// Removes its line from [content], with a blank `///` line that would be
  /// left next to it at an edge of the comment or next to another blank one.
  /// Also removes a `library;` that only had this comment.
  String removeFrom(String content) {
    var before = content.substring(0, start);
    var after = content.substring(consumeLineEnd(content, end));
    if (!_docLine.hasMatch(after) || _blankDocLine.hasMatch(after)) {
      before = before.replaceFirst(_blankDocLineAtEnd, '');
    }
    if (!_docLineAtEnd.hasMatch(before)) {
      after = after.replaceFirst(_blankDocLine, '');
    }
    final updated = '$before$after';
    final library = Directive.allIn(updated).firstOrNull;
    if (library == null ||
        library.keyword != 'library' ||
        library.isAnnotated ||
        library.body.trim().isNotEmpty ||
        library.start < before.length ||
        _docComment.hasMatch(updated.substring(0, library.start))) {
      return updated;
    }
    return updated.replaceRange(
      library.start,
      consumeLineEnd(updated, library.end),
      '',
    );
  }
}

final _docImport = RegExp(
  r'^[ \t]*(?<marker>///|/\*\*|\*)?[ \t]*@docImport[ \t]+(?<import>.*)$',
  multiLine: true,
);

final _docComment = RegExp(r'///|/\*\*');

/// A `///` line at the start of a text.
final _docLine = RegExp(r'^[ \t]*///');

final _blankDocLine = RegExp(r'^[ \t]*///[ \t]*\r?\n');

/// A `///` line at the end of a text.
final _docLineAtEnd = RegExp(r'(?<=^|\n)[ \t]*///[^\n]*\n$');

final _blankDocLineAtEnd = RegExp(r'(?<=^|\n)[ \t]*///[ \t]*\r?\n$');
