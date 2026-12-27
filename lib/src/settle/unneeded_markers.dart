/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:ciach/src/collect/candidate_collector.dart';
import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/settle/dead_spans.dart';
import 'package:ciach/src/settle/declaration_scanner.dart';
import 'package:ciach/src/source/ignore_markers.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:collection/collection.dart';

/// Returns a warning for each marker of [keptByMarkers] that keeps only
/// declarations and parameters that [unmarked], a scan that reads no markers,
/// doesn't report.
///
/// A marker that keeps something which that scan doesn't check, such as an
/// override, gets no warning: other options may report it.
List<String> unneededMarkers(
  Map<String, Map<MarkerAt, List<MarkedName>>> keptByMarkers, {
  required DeclarationScan unmarked,
  required String rootPath,
}) {
  final (:settled, :parameters, :parameterOwners, checked: _, collector: _) =
      unmarked;
  final reported = DeadSpans.of(
    [
      ...settled.unused,
      ...settled.docOnly,
      ...settled.testOnly,
      for (final (:finding, setters: _) in settled.neverRead) finding,
      ...parameters,
    ],
    rootPath,
    withReportOnly: true,
  );
  final checkedAt = {
    for (final candidate in unmarked.checked) candidate.namePosition: candidate,
  };
  final ownersByPath = parameterOwners.groupListsBy((owner) => owner.path);
  final parametersByPath = parameters.groupListsBy(
    (parameter) => absoluteUnder(parameter.filePath, rootPath),
  );

  /// Whether the parameters of [function] were checked and none is reported.
  bool hasOnlyUsedParameters(Candidate function) =>
      parameterOwners.contains(function) &&
      !(parametersByPath[function.path]?.any(
            (parameter) =>
                function.outline.range.contains(parameter.range.toRange.start),
          ) ??
          false);

  bool isUnneeded(String path, MarkedName name) {
    final (:position, :isParameter) = name;
    if (reported.covers(path, position)) {
      return false;
    }
    if (isParameter) {
      return ownersByPath[path]?.any(
            (owner) => owner.outline.range.contains(position),
          ) ??
          false;
    }
    final declaration = checkedAt[(path: path, name: position)];
    // A marker at a function also keeps its parameters.
    return declaration != null &&
        (!declaration.declaresReportableParameters ||
            hasOnlyUsedParameters(declaration));
  }

  return [
    for (final path in keptByMarkers.keys.sorted())
      for (final MapEntry(key: marker, value: names)
          in keptByMarkers[path]!.entries.sortedBy((entry) => entry.key.line))
        if (names.every((name) => isUnneeded(path, name)))
          '${relativePosix(path, rootPath)}:${marker.line + 1}: `// ${marker.marker}` is not needed: ciach reports nothing without it.',
  ];
}
