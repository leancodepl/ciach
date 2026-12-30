/*
 * AI-Provenance:
 *   harness: Claude Code
 */

import 'package:ciach/src/finder.dart';

import 'temp_package.dart';

/// Returns the names that a scan reports in a package made of [library]
/// in `lib/ops.dart`, [main] in `bin/main.dart` and [files] by path.
Future<Set<String>> findUnusedIn({
  required String library,
  required String main,
  Map<String, String> files = const {},
  bool skipOverrides = true,
  bool includePublic = true,
  bool transitive = false,
  List<String> exportedPackages = const [],
}) async {
  final root = writeTempPackage('ops', {
    'lib/ops.dart': library,
    'bin/main.dart': main,
    ...files,
  });
  final result = await Ciach(
    .new(
      rootPath: root.path,
      skipOverrides: skipOverrides,
      includePublic: includePublic,
      transitive: transitive,
      exportedPackages: exportedPackages,
    ),
  ).run();
  return result.unused.map((d) => d.qualifiedName).toSet();
}
