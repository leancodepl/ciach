/*
 * AI-Provenance:
 *   harness: Claude Code
 */

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/settle/dead_spans.dart';
import 'package:ciach/src/settle/removed_declarators.dart';
import 'package:ciach/src/settle/report_only.dart';
import 'package:ciach/src/settle/verdict.dart';
import 'package:ciach/src/source/side_effects.dart';
import 'package:ciach/src/source/source_index.dart';

/// Returns [findings] with each finding report-only whose removal would delete
/// an initializer that runs when an object is created and may have a side
/// effect.
///
/// A field that goes with its whole class doesn't count.
Map<Candidate, UnusedDeclaration> withEffectsKept(
  SourceIndex sources,
  Map<Candidate, UnusedDeclaration> findings,
  String rootPath,
) {
  final types = DeadSpans.of(
    findings.values.where((finding) => finding.container == null),
    rootPath,
  );
  return findings.reportOnlyWhere(
    (_, finding) =>
        !finding.removalBlocked &&
        finding
            .declarators(rootPath)
            .any(
              (declarator) =>
                  !types.covers(declarator.path, declarator.name) &&
                  sources.mayHaveEffectOnCreation(declarator),
            ),
    hint: Verdict.sideEffectHint,
  );
}
