/*
 * AI-Provenance:
 *   model: claude-fable-5-1
 *   harness: Claude Code
 */

import 'package:ciach/src/fetch/reference_fetch.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/settle/removed_declarators.dart';
import 'package:ciach/src/settle/verdict.dart';
import 'package:ciach/src/source/declarator_cuts.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show SymbolKind;

/// The text `--remove` deletes for a round's removable fields and top-level
/// variables, worked out from the analysis server's selection ranges.
final class VariableCuts {
  VariableCuts({required ReferenceFetch fetch, required SourceIndex sources})
    : _fetch = fetch,
      _sources = sources;

  final ReferenceFetch _fetch;
  final SourceIndex _sources;

  /// Returns [unused] with [UnusedDeclaration.cut] set on each removable field
  /// and top-level variable, both findings and coupled removals.
  ///
  /// It first fetches the selection ranges this needs, for these variables
  /// only. The cuts are worked out in one call, so two removed variables of
  /// one statement are cut as one. A finding whose own cut, or the cut of a
  /// variable coupled to it, can't be worked out becomes report-only, with
  /// [Verdict.noCutHint].
  Future<List<UnusedDeclaration>> withCuts(
    LspClient client,
    List<UnusedDeclaration> unused,
    String rootPath,
  ) async {
    final declarators = unused
        .whereNot((finding) => finding.removalBlocked)
        .expand((finding) => finding.declarators(rootPath))
        .toList();
    await _fetch.fetchDeclarators(client, declarators);
    await _fetch.fetchSelectionRangesAt(
      client,
      _sources.otherDeclaratorNames(declarators),
    );
    final cuts = _sources.declaratorCuts(declarators);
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
          coupledRemovals.any(
            (coupled) => lacksCut(coupled.kind, coupled.cut),
          )) {
        return finding.copyWith(removalBlocked: true, hint: Verdict.noCutHint);
      }
      return finding.copyWith(cut: cut, coupledRemovals: coupledRemovals);
    }

    return [
      for (final finding in unused)
        if (finding.removalBlocked) finding else withCuts(finding),
    ];
  }
}
