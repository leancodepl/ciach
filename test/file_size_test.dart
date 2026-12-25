/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

/// Checks that no Dart file in the repository grows past [_lineLimit] lines.
/// The files in [_longFiles] were longer when the check was added; each may
/// shrink but not grow, and leaves the list once it fits the limit.
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:collection/collection.dart';
import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

/// A file stays under about 500 lines; this leaves room for "about".
const _lineLimit = 550;

/// The files that were already past [_lineLimit], with their line counts
/// then. Split one before it grows.
const _longFiles = {
  'test/cli/config_test.dart': 1013,
  'lib/src/lsp/lsp_client.dart': 755,
  'test/remove/remover_test.dart': 712,
};

/// The directories whose Dart files are checked. `example/` is left out: it
/// holds the fixtures that ciach scans.
const _roots = [
  'bin',
  'lib',
  'test',
  'tool',
  'website/lib',
  'website/test',
  'website/tool',
];

void main() {
  test('Dart files stay under the line limit', () {
    final generated = _generatedGlobs();
    final errors = [
      for (final root in _roots)
        for (final file in Directory(root).listSync(recursive: true))
          if (file is File && _isChecked(file.path, generated))
            ?_error(p.posix.joinAll(p.split(file.path)), file),
      for (final path in _longFiles.keys)
        if (!File(path).existsSync())
          '$path no longer exists: remove it from `_longFiles`.',
    ];

    check(errors).isEmpty;
  });
}

bool _isChecked(String path, List<Glob> generated) =>
    path.endsWith('.dart') &&
    !p.split(path).contains('.dart_tool') &&
    generated.none((glob) => glob.matches(path));

String? _error(String path, File file) {
  final lines = file.readAsLinesSync().length;
  return switch (_longFiles[path]) {
    null when lines > _lineLimit =>
      '$path has $lines lines, more than $_lineLimit: split it.',
    final before? when lines > before =>
      '$path grew from $before to $lines lines: split it.',
    final _? when lines <= _lineLimit =>
      '$path has $lines lines now: remove it from `_longFiles`.',
    _ => null,
  };
}

/// The paths that `.gitattributes` marks as `linguist-generated`.
List<Glob> _generatedGlobs() => [
  for (final line in File('.gitattributes').readAsLinesSync())
    if (line.split(RegExp(r'\s+')) case [
      final pattern,
      ...final attributes,
    ] when attributes.contains('linguist-generated=true'))
      .new(pattern),
];
