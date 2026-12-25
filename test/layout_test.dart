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
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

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

final _import = RegExp(r"^import 'package:ciach/src/(?<path>[\w/]+\.dart)'");

void main() {
  final libSrc = Directory('lib/src');

  test('`lib/src/` holds no files at its root but the wiring', () {
    final rootFiles = libSrc.listSync().whereType<File>().map(
      (file) => p.basename(file.path),
    );

    check(rootFiles.toSet()).deepEquals(_rootFiles);
  });

  test('`lib/` and `tool/` parse text with petitparser, not with `RegExp`', () {
    final sources = [
      ...Directory('lib').listSync(recursive: true),
      ...Directory('tool').listSync(),
    ].whereType<File>().where((file) => file.path.endsWith('.dart'));

    check([
      for (final file in sources)
        if (file.readAsStringSync().contains('RegExp(')) file.path,
    ]).isEmpty;
  });

  test('every directory of `test/` mirrors one of `lib/src/`', () {
    final stages = libSrc.listSync().whereType<Directory>().map(
      (directory) => p.basename(directory.path),
    );
    final testDirectories = Directory('test')
        .listSync()
        .whereType<Directory>()
        .map((directory) => p.basename(directory.path));

    check(
      testDirectories.toSet().difference({...stages, ..._testOnlyDirectories}),
    ).isEmpty;
  });

  test('every directory of `lib/src/` has a layer', () {
    final layered = _layers.expand((layer) => layer).toSet();
    final stages = libSrc.listSync().whereType<Directory>().map(
      (directory) => p.basename(directory.path),
    );

    check(stages.toSet()).deepEquals(layered);
  });

  test('no file imports from a higher layer', () {
    final upward = [
      for (final file in libSrc.listSync(recursive: true).whereType<File>())
        if (file.path.endsWith('.dart'))
          for (final imported in _importsOf(file))
            if (_isUpward(_relative(file.path), imported))
              '${_relative(file.path)} -> $imported',
    ];

    check(upward.toSet().difference(_allowedUpwardImports)).isEmpty;
    check(
      _allowedUpwardImports.difference(upward.toSet()),
      because: 'Remove the imports that are gone from `_allowedUpwardImports`.',
    ).isEmpty;
  });
}

/// The paths below `lib/src/` that [file] imports.
Iterable<String> _importsOf(File file) => [
  for (final line in file.readAsLinesSync())
    ?_import.firstMatch(line)?.namedGroup('path'),
];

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
