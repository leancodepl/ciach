/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

/// Checks the blocks that are aligned by hand: the borders of a Markdown
/// table in a doc comment, and the trailing `#` comments of the lines of a
/// code sample in the user docs.
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:collection/collection.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

/// The directories whose Dart files are checked.
const _dartRoots = [
  'bin',
  'lib',
  'test',
  'tool',
  'website/lib',
  'website/test',
  'website/tool',
];

/// A trailing comment in a code sample: code, two or more spaces, `# `.
final _trailingComment = RegExp(r'\S {2,}# ');

void main() {
  test('the borders of a table in a doc comment are aligned', () {
    final errors = [
      for (final root in _dartRoots)
        for (final file in Directory(root).listSync(recursive: true))
          if (file is File &&
              file.path.endsWith('.dart') &&
              !p.split(file.path).contains('.dart_tool'))
            for (final row in _misalignedRows(
              file.readAsLinesSync(),
              _tableBorders,
            ))
              '${file.path}:$row',
    ];

    check(errors).isEmpty;
  });

  test('the trailing comments of a code sample in the docs are aligned', () {
    final docs = [
      File('README.md'),
      for (final file in Directory(
        'website/content',
      ).listSync(recursive: true).whereType<File>())
        if (file.path.endsWith('.md')) file,
    ];
    final errors = [
      for (final file in docs)
        for (final row in _misalignedRows(
          _codeSampleLines(file.readAsLinesSync()),
          _commentColumn,
        ))
          '${file.path}:$row',
    ];

    check(errors).isEmpty;
  });
}

/// The 1-based numbers of the [lines] whose [columnsOf] differ from those of
/// the line before them in the same block. A block is a run of lines for
/// which [columnsOf] returns non-null; a `null` line ends a block.
Iterable<int> _misalignedRows(
  Iterable<String?> lines,
  List<int>? Function(String line) columnsOf,
) sync* {
  List<int>? previous;
  for (final (i, line) in lines.indexed) {
    final columns = line?.let(columnsOf);
    if (previous != null &&
        columns != null &&
        !const ListEquality<int>().equals(previous, columns)) {
      yield i + 1;
    }
    previous = columns;
  }
}

/// The columns of the `|` borders of [line] when it is a table row in a doc
/// comment.
List<int>? _tableBorders(String line) => line.trimLeft().startsWith('/// |')
    ? [
        for (final (i, char) in line.split('').indexed)
          if (char == '|') i,
      ]
    : null;

/// The column of the `#` that starts the trailing comment of [line], if it
/// has one.
List<int>? _commentColumn(String line) =>
    _trailingComment.firstMatch(line)?.end.let((end) => [end - 2]);

/// [lines] with every line outside a fenced code block, and every fence,
/// replaced by `null`, so that the blocks of a code sample end at its fence.
Iterable<String?> _codeSampleLines(List<String> lines) sync* {
  var inFence = false;
  for (final line in lines) {
    final isFence = line.trimLeft().startsWith('```');
    if (isFence) {
      inFence = !inFence;
    }
    yield inFence && !isFence ? line : null;
  }
}
