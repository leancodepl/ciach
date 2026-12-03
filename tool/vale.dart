/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

/// Runs Vale on the prose of the repository: the Markdown files, and the
/// comments of the Dart files that are not generated.
///
/// Usage: `dart run tool/vale.dart`, from the repository root, with `vale` on
/// the `PATH`. Vale can't parse Dart, so the comments of each Dart file are
/// written as Markdown to a temporary directory, and each alert in that file
/// is printed at its place in the Dart file.
library;

import 'dart:convert';
import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:ciach/src/util/plural.dart';
import 'package:ciach/src/workspace/file_discovery.dart';
import 'package:ciach/src/workspace/packages.dart';
import 'package:collection/collection.dart';
import 'package:path/path.dart' as p;

Future<void> main() async {
  final files = filesUnder(Directory.current).map(p.relative).sorted();
  final temp = Directory.systemTemp.createTempSync('ciach_vale');
  try {
    // The path that Vale reads, mapped to the file that it was written for.
    final prose = <String, ({String path, CommentProse? comments})>{
      for (final path in files.where((path) => p.extension(path) == '.md'))
        path: (path: path, comments: null),
      for (final path in files.where((path) => p.extension(path) == '.dart'))
        if (_commentsOf(path) case final comments?)
          _write(temp, path, comments.markdown): (
            path: path,
            comments: comments,
          ),
    };
    final alerts = _alerts(await _runVale(prose.keys), prose).sorted();
    if (alerts.isNotEmpty) {
      stdout.writeln(alerts.join('\n'));
      stderr.writeln('Vale found ${plural(alerts.length, 'alert', 'alerts')}.');
      exitCode = 1;
    }
  } finally {
    temp.deleteSync(recursive: true);
  }
}

/// The comments of the Dart file at [path], or `null` when the file is
/// generated or has no comments to check.
CommentProse? _commentsOf(String path) {
  final source = File(path).readAsStringSync();
  if (isGeneratedBanner(source)) {
    return null;
  }
  final comments = CommentProse.fromDart(source);
  return comments.markdown.isEmpty ? null : comments;
}

/// Writes [markdown] under [temp], at [path] with `.md` added, and returns
/// the path of the new file.
String _write(Directory temp, String path, String markdown) {
  final file = File(p.join(temp.path, '$path.md'))
    ..createSync(recursive: true)
    ..writeAsStringSync(markdown);
  return file.path;
}

/// Returns the JSON output of Vale for [paths], keyed by path.
Future<Map<String, Object?>> _runVale(Iterable<String> paths) async {
  final ProcessResult result;
  try {
    result = await Process.run('vale', ['--output=JSON', ...paths]);
  } on ProcessException {
    stderr.writeln(
      'Could not run `vale`. Install it from https://vale.sh/docs/install.',
    );
    exit(2);
  }
  // Vale exits with 1 when it finds an error-level alert, and with 2 when it
  // can't run.
  if (result.exitCode > 1) {
    stderr.write(result.stderr);
    exit(2);
  }
  return jsonDecode(result.stdout as String) as Map<String, Object?>;
}

/// Returns the alerts in [output], each at its place in the file that the
/// path in [prose] names.
Iterable<ValeAlert> _alerts(
  Map<String, Object?> output,
  Map<String, ({String path, CommentProse? comments})> prose,
) sync* {
  for (final MapEntry(key: valePath, :value) in output.entries) {
    final (:path, :comments) = prose[valePath]!;
    for (final alert in value! as List<Object?>) {
      if (alert case {
        'Line': final int line,
        'Span': [final int column, _],
        'Check': final String check,
        'Message': final String message,
      }) {
        final position =
            comments?.dartPosition(line, column) ??
            (line: line, column: column);
        yield .new(
          path: path,
          line: position.line,
          column: position.column,
          check: check,
          message: message,
        );
      }
    }
  }
}

/// An alert of Vale, at a 1-based [line] and [column] of the file at [path].
class ValeAlert implements Comparable<ValeAlert> {
  const ValeAlert({
    required this.path,
    required this.line,
    required this.column,
    required this.check,
    required this.message,
  });

  final String path;
  final int line;
  final int column;
  final String check;
  final String message;

  @override
  int compareTo(ValeAlert other) => switch (path.compareTo(other.path)) {
    0 => switch (line.compareTo(other.line)) {
      0 => column.compareTo(other.column),
      final byLine => byLine,
    },
    final byPath => byPath,
  };

  @override
  String toString() => ['$path:$line:$column', check, message].join('  ');
}

/// The comments of a Dart file as Markdown, with the place in the Dart file
/// of each Markdown line.
///
/// Each run of `//` or `///` comments on consecutive lines becomes one
/// paragraph, so that a sentence that wraps over several lines reads as one.
/// A blank line separates each run from the next one.
class CommentProse {
  const CommentProse._(this._lines, this._origins);

  /// Collects the comments of the Dart [source]. The comments that address a
  /// tool rather than a reader, such as `// ignore:` and the `AI-Provenance`
  /// header, are left out.
  factory CommentProse.fromDart(String source) {
    final paragraphs = _comments(source)
        .splitBetween((previous, comment) => !comment.continues(previous))
        .map((comments) => [for (final comment in comments) ...comment.lines])
        .whereNot((lines) => lines.first.text.startsWith('AI-Provenance:'));
    final lines = [
      for (final (index, paragraph) in paragraphs.indexed) ...[
        if (index > 0) null,
        ...paragraph,
      ],
    ];
    return ._(
      [for (final line in lines) line?.text ?? ''],
      [for (final line in lines) line?.origin],
    );
  }

  final List<String> _lines;

  /// For each of [_lines], the 1-based line and the 0-based column in the Dart
  /// source where its text starts, or `null` for a blank line between two
  /// paragraphs.
  final List<_Position?> _origins;

  String get markdown => _lines.isEmpty ? '' : '${_lines.join('\n')}\n';

  /// Returns the 1-based line and column in the Dart source of the character
  /// at the 1-based [line] and [column] of [markdown]. Like Vale, [column]
  /// counts Unicode code points, and the result counts UTF-16 code units,
  /// like the Dart analyzer.
  ({int line, int column}) dartPosition(int line, int column) {
    final origin = _origins[line - 1]!;
    final before = String.fromCharCodes(
      _lines[line - 1].runes.take(column - 1),
    );
    return (line: origin.line, column: origin.column + before.length + 1);
  }
}

typedef _Position = ({int line, int column});

typedef _Line = ({String text, _Position origin});

/// A comment of a Dart file: its [lines], its [marker], `//` or `///`, or
/// `null` for a block comment, and whether it [trails] code on its first line.
class _Comment {
  const _Comment(this.lines, {required this.marker, required this.trails});

  final List<_Line> lines;
  final String? marker;
  final bool trails;

  /// Whether this comment continues the paragraph of [previous]: both are
  /// `//` comments or both are `///` comments, on consecutive lines, and
  /// neither trails code.
  bool continues(_Comment previous) =>
      marker != null &&
      marker == previous.marker &&
      !trails &&
      !previous.trails &&
      lines.first.origin.line == previous.lines.last.origin.line + 1;
}

/// Returns the comments of the Dart [source], without the ones that address a
/// tool, such as `// ignore: …`.
Iterable<_Comment> _comments(String source) sync* {
  final result = parseString(content: source, throwIfDiagnostics: false);
  final lineInfo = result.lineInfo;
  for (final token in _commentTokens(result.unit.beginToken)) {
    final lexeme = token.lexeme;
    if (_directive.hasMatch(lexeme)) {
      continue;
    }
    final location = lineInfo.getLocation(token.offset);
    final start = (
      line: location.lineNumber,
      column: location.columnNumber - 1,
    );
    final marker = const ['///', '//'].firstWhereOrNull(lexeme.startsWith);
    final lines =
        marker?.let((marker) => [_lineCommentLine(lexeme, marker, start)]) ??
        _blockCommentLines(lexeme, start);
    if (lines.isNotEmpty) {
      yield .new(
        lines,
        marker: marker,
        trails:
            source
                .substring(token.offset - start.column, token.offset)
                .trim() !=
            '',
      );
    }
  }
}

/// A comment that addresses a tool: `// ignore: …`, `// ignore_for_file: …`
/// or `// dart format off`.
final _directive = RegExp(r'^//\s*(?:ignore(?:_for_file)?:|dart format )');

/// Yields the comments before each token, from [token] to the end of the
/// file.
Iterable<Token> _commentTokens(Token token) sync* {
  for (Token? current = token; current != null; current = current.next) {
    for (
      Token? comment = current.precedingComments;
      comment != null;
      comment = comment.next
    ) {
      yield comment;
    }
    if (current.isEof) {
      return;
    }
  }
}

/// The text of the `//` or `///` comment [lexeme] after its [marker] and one
/// space.
_Line _lineCommentLine(String lexeme, String marker, _Position start) {
  final skipped = lexeme.startsWith('$marker ')
      ? marker.length + 1
      : marker.length;
  return (
    text: lexeme.substring(skipped),
    origin: (line: start.line, column: start.column + skipped),
  );
}

/// The lines of the block comment [lexeme], without `/*`, `/**`, `*/`, the
/// `*` that starts each line, and the empty lines that `/*` and `*/` leave
/// on lines of their own.
List<_Line> _blockCommentLines(String lexeme, _Position start) {
  final lines = [
    for (final (index, line) in lexeme.split('\n').indexed)
      if (_blockLine.firstMatch(line)! case final match)
        (
          text: match.namedGroup('text')!,
          origin: (
            line: start.line + index,
            column:
                (index == 0 ? start.column : 0) +
                match.namedGroup('prefix')!.length,
          ),
        ),
  ];
  final first = lines.indexWhere((line) => line.text.isNotEmpty);
  return first == -1
      ? const []
      : lines.sublist(
          first,
          lines.lastIndexWhere((line) => line.text.isNotEmpty) + 1,
        );
}

/// A line of a block comment: the `/*`, `/**` or `*` that starts it, and its
/// text, without the `*/` that ends the comment.
final _blockLine = RegExp(
  r'^(?<prefix>\s*(?:/\*(?:\*(?!/))?|\*(?!/))? ?)(?<text>.*?)\s*(?:\*/)?$',
);
