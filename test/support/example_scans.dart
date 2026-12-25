/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

/// Scans of `example/` for the tests under `test/finder/`.
library;

import 'dart:collection';

import 'package:ciach/src/conventions/entry_points.dart';
import 'package:ciach/src/finder.dart';
import 'package:ciach/src/model/finder_options.dart';
import 'package:ciach/src/model/finder_result.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show SymbolKind;

import 'example_package.dart';

// A scan only reads `example/`, so the tests that pass equal arguments to
// `runFinder` share one scan.
final _scans = HashMap<List<Object?>, Future<FinderResult>>(
  equals: const DeepCollectionEquality().equals,
  hashCode: const DeepCollectionEquality().hash,
);

Future<FinderResult> runFinder({
  bool includePublic = true,
  bool skipOverrides = true,
  Set<SymbolKind>? kinds,
  // The scenario fixtures under lib/scenarios/ are scanned only by their
  // dedicated tests; exclude them from the default-run assertions.
  List<String> exclude = const ['lib/scenarios/**'],
  List<String> include = const [],
  List<EntryPoint> entryPoints = const [],
  bool transitive = false,
  bool unusedUnionMembers = false,
  bool reportToJson = false,
  List<String> exportedPackages = const [],
}) => _scans.putIfAbsent(
  [
    includePublic,
    skipOverrides,
    kinds,
    exclude,
    include,
    entryPoints,
    transitive,
    unusedUnionMembers,
    reportToJson,
    exportedPackages,
  ],
  () => Ciach(
    .new(
      rootPath: examplePath,
      includePublic: includePublic,
      exportedPackages: exportedPackages,
      skipOverrides: skipOverrides,
      kinds: kinds ?? FinderOptions.defaultKinds,
      excludeGlobs: exclude,
      includeGlobs: include,
      entryPoints: entryPoints,
      transitive: transitive,
      unusedUnionMembers: unusedUnionMembers,
      reportToJson: reportToJson,
    ),
  ).run(),
);

Future<Set<String>> findUnused({
  bool includePublic = true,
  bool skipOverrides = true,
  Set<SymbolKind>? kinds,
  List<String> exclude = const ['lib/scenarios/**'],
  List<String> include = const [],
}) async {
  final result = await runFinder(
    includePublic: includePublic,
    skipOverrides: skipOverrides,
    kinds: kinds,
    exclude: exclude,
    include: include,
  );
  return result.unused.map((d) => d.qualifiedName).toSet();
}

Future<Set<String>> findDocOnly() async {
  final result = await runFinder();
  return result.docOnly.map((d) => d.qualifiedName).toSet();
}

UnusedDeclaration? findByQualified(FinderResult result, String qualified) =>
    result.unused.firstWhereOrNull((d) => d.qualifiedName == qualified);
