/*
 * AI-Provenance:
 *   model: claude-fable-5-1
 *   harness: Claude Code
 */

import 'package:ciach/src/fetch/reference_fetch.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/settle/dead_spans.dart';
import 'package:ciach/src/settle/verdict.dart';
import 'package:ciach/src/source/declarator_cuts.dart';
import 'package:ciach/src/source/side_effects.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:ciach/src/util/reachability.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show SymbolKind;

typedef _Declaration = ({String path, DeclarationRange range});

/// The text `--remove` deletes for a round's removable fields and top-level
/// variables, worked out from the analysis server's selection ranges, and which
/// fields stay because of their initializer.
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
  /// [Verdict.noCutHint]. A finding that [_withoutSideEffects] keeps becomes
  /// report-only too.
  Future<List<UnusedDeclaration>> withCuts(
    LspClient client,
    List<UnusedDeclaration> unused,
    String rootPath,
  ) async {
    await _fetchAt(
      client,
      unused
          .whereNot((finding) => finding.removalBlocked)
          .expand((finding) => _declaratorsOf(finding, rootPath)),
    );
    final findings = await _withoutSideEffects(client, unused, rootPath);
    final declarators = findings
        .whereNot((finding) => finding.removalBlocked)
        .expand((finding) => _declaratorsOf(finding, rootPath))
        .toList();
    await _fetch.fetchSelectionRangesAt(
      client,
      _sources.otherDeclaratorNames(declarators),
    );
    final cuts = _sources.declaratorCuts(declarators);
    UnusedDeclaration withCuts(UnusedDeclaration finding) {
      final cut = _isDeclarator(finding.kind)
          ? cuts[_ofFinding(finding, rootPath)]
          : null;
      final coupledRemovals = [
        for (final coupled in finding.coupledRemovals)
          if (_isDeclarator(coupled.kind))
            (
              filePath: coupled.filePath,
              kind: coupled.kind,
              range: coupled.range,
              fullRange: coupled.fullRange,
              cut: cuts[_ofCoupled(coupled, rootPath)],
            )
          else
            coupled,
      ];
      bool lacksCut(SymbolKind kind, DeclarationRange? cut) =>
          _isDeclarator(kind) && cut == null;
      if (lacksCut(finding.kind, cut) ||
          coupledRemovals.any(
            (coupled) => lacksCut(coupled.kind, coupled.cut),
          )) {
        return finding.copyWith(removalBlocked: true, hint: Verdict.noCutHint);
      }
      return finding.copyWith(cut: cut, coupledRemovals: coupledRemovals);
    }

    return [
      for (final finding in findings)
        if (finding.removalBlocked) finding else withCuts(finding),
    ];
  }

  /// Makes each finding in [unused] report-only when its removal would delete
  /// an initializer that may have a side effect.
  ///
  /// A member that overrides, or is overridden by, such a finding becomes
  /// report-only with it: after `abstract int get x;` stays because of one
  /// class that implements it, every other class has to implement it too. A
  /// member that goes with its whole class keeps nothing.
  Future<List<UnusedDeclaration>> _withoutSideEffects(
    LspClient client,
    List<UnusedDeclaration> unused,
    String rootPath,
  ) async {
    final types = DeadSpans.of(
      unused.where((finding) => finding.container == null),
      rootPath,
    );
    final removable = unused.whereNot((finding) => finding.removalBlocked);
    final initializers = {
      for (final finding in removable)
        finding: [
          for (final declarator in _declaratorsOf(finding, rootPath))
            if (!types.covers(declarator.path, declarator.name))
              if (_sources.initializerRunOnCreation(declarator)
                  case final initializer?)
                (path: declarator.path, value: initializer),
        ],
    };
    await _fetch.fetchSelectionRangesAt(client, [
      for (final (:path, :value) in initializers.values.flattened)
        ..._sources.effectProbesIn(path, value),
    ]);
    final withSideEffect = {
      for (final MapEntry(key: finding, value: ofFinding)
          in initializers.entries)
        if (!ofFinding.every(
          (initializer) =>
              _sources.hasNoSideEffect(initializer.path, initializer.value),
        ))
          finding,
    };
    final kept = _withOverrides(withSideEffect, removable);
    return [
      for (final finding in unused)
        if (kept.contains(finding))
          finding.copyWith(
            removalBlocked: true,
            hint: withSideEffect.contains(finding)
                ? Verdict.sideEffectHint
                : Verdict.keptOverrideHint,
          )
        else
          finding,
    ];
  }

  /// Returns [kept] with the findings among [removable] whose removal deletes
  /// a declaration that the removal of one of them deletes too.
  static Set<UnusedDeclaration> _withOverrides(
    Set<UnusedDeclaration> kept,
    Iterable<UnusedDeclaration> removable,
  ) {
    Iterable<_Declaration> deletedBy(UnusedDeclaration finding) => [
      (path: finding.filePath, range: finding.range),
      for (final coupled in finding.coupledRemovals)
        (path: coupled.filePath, range: coupled.range),
    ];
    final deleting = <_Declaration, List<UnusedDeclaration>>{};
    for (final finding in removable) {
      for (final declaration in deletedBy(finding)) {
        deleting.putIfAbsent(declaration, () => []).add(finding);
      }
    }
    return reachableFrom(
      kept,
      (finding) => deletedBy(finding).expand((d) => deleting[d]!),
    );
  }

  Future<void> _fetchAt(LspClient client, Iterable<DeclaratorAt> declarators) =>
      _fetch.fetchSelectionRangesAt(client, [
        for (final (:path, :name) in declarators) (path: path, position: name),
      ]);

  static bool _isDeclarator(SymbolKind kind) => declaratorKinds.contains(kind);

  /// The fields and top-level variables that the removal of [finding] deletes.
  static List<DeclaratorAt> _declaratorsOf(
    UnusedDeclaration finding,
    String rootPath,
  ) => [
    if (_isDeclarator(finding.kind)) _ofFinding(finding, rootPath),
    for (final coupled in finding.coupledRemovals)
      if (_isDeclarator(coupled.kind)) _ofCoupled(coupled, rootPath),
  ];

  static DeclaratorAt _ofFinding(UnusedDeclaration finding, String rootPath) =>
      (
        path: absoluteUnder(finding.filePath, rootPath),
        name: .new(line: finding.line - 1, character: finding.column - 1),
      );

  static DeclaratorAt _ofCoupled(CoupledRemoval coupled, String rootPath) => (
    path: absoluteUnder(coupled.filePath, rootPath),
    name: .new(
      line: coupled.range.startLine,
      character: coupled.range.startColumn,
    ),
  );
}
