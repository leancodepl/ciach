/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/settle/dead_spans.dart';
import 'package:ciach/src/settle/removed_declarators.dart';
import 'package:ciach/src/settle/verdict.dart';
import 'package:ciach/src/source/side_effects.dart';
import 'package:ciach/src/source/source_index.dart';

/// Returns [unused] with each finding report-only whose removal would delete
/// an initializer that runs when an object is created and may have a side
/// effect.
///
/// A field that goes with its whole class doesn't count.
List<UnusedDeclaration> withEffectsKept(
  SourceIndex sources,
  List<UnusedDeclaration> unused,
  String rootPath,
) {
  final types = DeadSpans.of(
    unused.where((finding) => finding.container == null),
    rootPath,
  );
  return [
    for (final finding in unused)
      if (!finding.removalBlocked &&
          finding
              .declarators(rootPath)
              .any(
                (declarator) =>
                    !types.covers(declarator.path, declarator.name) &&
                    sources.mayHaveEffectOnCreation(declarator),
              ))
        finding.copyWith(removalBlocked: true, hint: Verdict.sideEffectHint)
      else
        finding,
  ];
}
