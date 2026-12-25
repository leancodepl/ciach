/*
 * AI-Provenance:
 *   harness: Claude Code
 */

import 'package:ciach/src/fetch/reference_fetch.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/settle/dead_spans.dart';
import 'package:ciach/src/settle/removed_declarators.dart';
import 'package:ciach/src/settle/verdict.dart';
import 'package:ciach/src/source/side_effects.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/util/reachability.dart';
import 'package:collection/collection.dart';

typedef _Declaration = ({String path, DeclarationRange range});

/// Keeps the unused fields whose initializer runs when an object is created
/// and may have a side effect.
final class InitializerEffects {
  InitializerEffects({
    required ReferenceFetch fetch,
    required SourceIndex sources,
  }) : _fetch = fetch,
       _sources = sources;

  final ReferenceFetch _fetch;
  final SourceIndex _sources;

  /// Makes each finding in [unused] report-only when its removal would delete
  /// an initializer that may have a side effect.
  ///
  /// A member that overrides, or is overridden by, such a finding becomes
  /// report-only with it: after `abstract int get x;` stays because of one
  /// class that implements it, every other class has to implement it too. A
  /// member that goes with its whole class keeps nothing.
  Future<List<UnusedDeclaration>> withEffectsKept(
    LspClient client,
    List<UnusedDeclaration> unused,
    String rootPath,
  ) async {
    final types = DeadSpans.of(
      unused.where((finding) => finding.container == null),
      rootPath,
    );
    final removable = unused
        .whereNot((finding) => finding.removalBlocked)
        .toList();
    await _fetch.fetchDeclarators(
      client,
      removable.expand((finding) => finding.declarators(rootPath)),
    );
    final initializers = {
      for (final finding in removable)
        finding: [
          for (final declarator in finding.declarators(rootPath))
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
}
