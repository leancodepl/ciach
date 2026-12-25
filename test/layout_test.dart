/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

/// Checks how `lib/src/` and `test/` are organized: code sits in the
/// directory of its stage, a lower stage doesn't import a higher one, the
/// tests mirror the stages, and text is parsed in one way.
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:collection/collection.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import 'support/dart_files.dart';

/// The directories of `lib/src/`, from the lowest layer to the highest. A
/// file may import from its own layer and the layers below it.
const _layers = [
  {'util'},
  {'model'},
  {'lsp'},
  {'source'},
  {'workspace'},
  {'conventions', 'project_config'},
  {'collect'},
  {'fetch'},
  {'settle'},
  {'remove'},
  {'report'},
  {'cli'},
];

/// The exceptions to the order of [_layers]: the imports from a lower layer
/// to a higher one that existed when the check was added, as
/// `importing file -> imported file` below `lib/src/`. Don't add more.
const _allowedUpwardImports = {
  'conventions/conditional_imports.dart -> collect/candidates.dart',
  'conventions/conditional_imports.dart -> settle/reference_classifier.dart',
  'conventions/flutter_widgets.dart -> collect/candidates.dart',
  'conventions/freezed.dart -> collect/candidates.dart',
  'conventions/gen_l10n.dart -> collect/candidates.dart',
  'conventions/serialization.dart -> collect/candidates.dart',
  'lsp/semantic_tokens.dart -> source/symbols.dart',
  'model/finder_options.dart -> conventions/entry_points.dart',
  'model/finder_options.dart -> conventions/gen_l10n.dart',
  'source/directives.dart -> workspace/packages.dart',
  'source/syntax_rules.dart -> collect/candidates.dart',
  'workspace/packages.dart -> project_config/project_files.dart',
  'workspace/path_dependents.dart -> project_config/project_files.dart',
};

/// The files that wire the stages, the only ones at the `lib/src/` root.
const _rootFiles = {'finder.dart', 'version.dart'};

/// The directories of `test/` that hold no stage's tests: the end-to-end
/// runs, shared helpers and the tests of `tool/`.
const _testOnlyDirectories = {'finder', 'support', 'tool'};

void main() {
  final stages = _directoriesIn('lib/src');

  test('`lib/src/` holds no files at its root but the wiring', () {
    check({
      for (final file in Directory('lib/src').listSync().whereType<File>())
        p.basename(file.path),
    }).deepEquals(_rootFiles);
  });

  test('`lib/` and `tool/` parse text with petitparser, not with `RegExp`', () {
    // Only the scripts in `tool/`, not the package below it.
    final sources = [
      ...dartFilesUnder('lib'),
      ...dartFilesUnder('tool').where((file) => p.dirname(file.path) == 'tool'),
    ];

    check([
      for (final file in sources)
        if (file.readAsStringSync().contains('RegExp(')) file.path,
    ]).isEmpty;
  });

  test('every directory of `test/` mirrors one of `lib/src/`', () {
    check(
      _directoriesIn('test').difference({...stages, ..._testOnlyDirectories}),
    ).isEmpty;
  });

  test('every directory of `lib/src/` has a layer', () {
    check(stages).deepEquals(_layers.flattened.toSet());
  });

  test('no file imports from a higher layer', () {
    final upward = {
      for (final file in dartFilesUnder('lib/src'))
        for (final imported in _importsOf(file))
          if (_isUpward(_relative(file.path), imported))
            '${_relative(file.path)} -> $imported',
    };

    check(upward.difference(_allowedUpwardImports)).isEmpty;
    check(
      _allowedUpwardImports.difference(upward),
      because: 'Remove the imports that are gone from `_allowedUpwardImports`.',
    ).isEmpty;
  });
}

/// The names of the directories in [directory].
Set<String> _directoriesIn(String directory) => {
  for (final child in Directory(directory).listSync().whereType<Directory>())
    p.basename(child.path),
};

/// The paths below `lib/src/` that [file] imports.
Iterable<String> _importsOf(File file) {
  const prefix = "import 'package:ciach/src/";
  return [
    for (final line in file.readAsLinesSync())
      if (line.startsWith(prefix))
        line.substring(prefix.length, line.indexOf("'", prefix.length)),
  ];
}

/// [path] below `lib/src/`, with `/` separators.
String _relative(String path) =>
    p.posix.joinAll(p.split(p.relative(path, from: 'lib/src')));

bool _isUpward(String importing, String imported) =>
    switch ((_layerOf(importing), _layerOf(imported))) {
      (final from?, final to?) => to > from,
      _ => false,
    };

/// The index in [_layers] of the directory that [path] is in, or `null` for
/// a file at the `lib/src/` root.
int? _layerOf(String path) => switch (p.posix.split(path)) {
  [final directory, _, ...] => _layers.indexWhere(
    (layer) => layer.contains(directory),
  ),
  _ => null,
};
