/*
 * AI-Provenance:
 *   model: claude-fable-5-1
 *   harness: Claude Code
 */

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/settle/removed_declarators.dart';
import 'package:ciach/src/settle/verdict.dart';
import 'package:ciach/src/source/declarator_cuts.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show SymbolKind;

/// Returns [findings] with [UnusedDeclaration.cut], the text `--remove` deletes,
/// set on each removable field and top-level variable, both findings and coupled
/// removals.
///
/// The cuts are worked out in one call, so two removed variables of one
/// statement are cut as one. A finding whose own cut, or the cut of a variable
/// coupled to it, can't be worked out becomes report-only, with
/// [Verdict.noCutHint].
Map<Candidate, UnusedDeclaration> withVariableCuts(
  SourceIndex sources,
  Map<Candidate, UnusedDeclaration> findings,
  String rootPath,
) {
  final cuts = sources.declaratorCuts(
    findings.values
        .whereNot((finding) => finding.removalBlocked)
        .expand((finding) => finding.declarators(rootPath)),
  );
  UnusedDeclaration withCuts(UnusedDeclaration finding) {
    final cut = declaratorKinds.contains(finding.kind)
        ? cuts[finding.declaratorAt(rootPath)]
        : null;
    final coupledRemovals = [
      for (final coupled in finding.coupledRemovals)
        if (declaratorKinds.contains(coupled.kind))
          (
            filePath: coupled.filePath,
            kind: coupled.kind,
            range: coupled.range,
            fullRange: coupled.fullRange,
            cut: cuts[coupled.declaratorAt(rootPath)],
          )
        else
          coupled,
    ];
    bool lacksCut(SymbolKind kind, DeclarationRange? cut) =>
        declaratorKinds.contains(kind) && cut == null;
    if (lacksCut(finding.kind, cut) ||
        coupledRemovals.any((coupled) => lacksCut(coupled.kind, coupled.cut))) {
      return finding.copyWith(removalBlocked: true, hint: Verdict.noCutHint);
    }
    return finding.copyWith(cut: cut, coupledRemovals: coupledRemovals);
  }

  return {
    for (final MapEntry(key: candidate, value: finding) in findings.entries)
      candidate: finding.removalBlocked ? finding : withCuts(finding),
  };
}
