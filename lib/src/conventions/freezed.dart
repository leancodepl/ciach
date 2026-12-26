/*
 * AI-Provenance:
 *   model: claude-opus-4-8
 *   harness: Claude Code
 *   plugins:
 *     - lean-ai-provenance
 *   skills:
 *     - mark-ai-provenance
 */

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:ciach/src/source/syntax_rules.dart';

/// Returns the redirecting-factory arms among the candidates in [statuses] of a
/// `@freezed`/`@Freezed` union with a referenced `fromJson`.
///
/// Only the generated `fromJson` constructs the arms, so a reference search
/// finds no uses of them. An arm that `fromJson` never constructs is returned
/// too, because nothing in the code tells it apart.
Set<Candidate> deserializationOnlyArms(
  Map<Candidate, RefStatus> statuses,
  SourceIndex sources,
) {
  final unionsWithUsedFromJson = {
    for (final MapEntry(key: c, value: status) in statuses.entries)
      if (c.symbol.kind == .constructor &&
          status == .used &&
          c.symbol.declarationName(c.container) == 'fromJson')
        ?c.parent,
  };
  return {
    for (final MapEntry(key: c, value: status) in statuses.entries)
      if (c.parent case final type?
          when c.symbol.kind == .constructor &&
              status == .unused &&
              unionsWithUsedFromJson.contains(type) &&
              _isFreezed(type, sources) &&
              sources.isRedirectingFactory(c))
        c,
  };
}

/// Whether `@freezed` or `@Freezed` annotates [type].
bool _isFreezed(Candidate type, SourceIndex sources) => sources
    .leadingMetadata(type.path, type.outline)
    .any(
      (t) => t.isAnnotationNamed('freezed') || t.isAnnotationNamed('Freezed'),
    );
