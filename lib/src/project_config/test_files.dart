/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:ciach/src/project_config/project_files.dart';
import 'package:ciach/src/util/cached_map.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:ciach/src/workspace/packages.dart';
import 'package:path/path.dart' as p;

/// Decides whether a file is a test file of its package. A test file is in the
/// package's `test/`, `integration_test/`, `test_driver/` or `patrol_test/`
/// directory, or in the directory that `test_directory` under `patrol:` in
/// its `pubspec.yaml` names.
final class TestFiles {
  final _packages = PackageResolver();

  /// The absolute test directories of each package, by its root.
  late final _directoriesOf = CachedMap<String, List<String>>(_directories);

  static const _defaultDirectories = [
    'test',
    'integration_test',
    'test_driver',
    'patrol_test',
  ];

  /// Whether each file is a test file, by its absolute path.
  late final _isTestFile = CachedMap<String, bool>(
    (path) =>
        _packages
            .packageRootOf(p.dirname(path))
            ?.let(_directoriesOf.get)
            .any((directory) => p.isWithin(directory, path)) ??
        false,
  );

  /// Whether the file at the absolute [path] is a test file of the package
  /// that contains it.
  bool contains(String path) => _isTestFile[path];

  List<String> _directories(String packageRoot) => [
    for (final directory in [
      ..._defaultDirectories,
      if (readPubspec(packageRoot).yaml case {
        'patrol': {'test_directory': final String patrolDirectory},
      })
        patrolDirectory,
    ])
      p.normalize(p.join(packageRoot, directory)),
  ];
}
