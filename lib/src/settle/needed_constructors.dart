/*
 * AI-Provenance:
 *   harness: Claude Code
 */

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/collect/declaration_signatures.dart';
import 'package:ciach/src/lsp/outline.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/settle/dead_spans.dart';
import 'package:ciach/src/settle/removable.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/syntax_rules.dart';
import 'package:ciach/src/util/extensions.dart';

/// Keeps the unused constructors that a class can't lose, because a field that
/// stays gets its value only from them, as `x` does in
/// `class A { int x; A(this.x); }`.
final class NeededConstructors {
  NeededConstructors({
    required DeclarationSignatures signatures,
    required SourceIndex sources,
    required String rootPath,
  }) : _signatures = signatures,
       _sources = sources,
       _rootPath = rootPath;

  final DeclarationSignatures _signatures;
  final SourceIndex _sources;
  final String _rootPath;

  final _hints = <Candidate, String>{};

  /// The hint for [constructor] when [keepIn] has kept it, and `null`
  /// otherwise.
  String? hintFor(Candidate constructor) => _hints[constructor];

  /// Keeps each constructor among the removable findings that a field needs,
  /// and returns the findings without them, or `null` when there are none to
  /// keep. [candidateOf] maps each finding to its index in [candidates].
  Future<Map<UnusedDeclaration, int>?> keepIn(
    List<Candidate> candidates,
    Map<UnusedDeclaration, int> candidateOf,
  ) async {
    final removed = DeadSpans.of(candidateOf.keys, _rootPath);
    final fieldsOf = <DeclKey, List<String>>{};
    final kept = <Candidate, String>{};
    for (final i in removableIndices(candidateOf)) {
      final candidate = candidates[i];
      if ((candidate.containerKey, candidate.containerOutline) case (
        final key?,
        final type?,
      ) when candidate.symbol.kind == .constructor) {
        final fields = fieldsOf[key] ??= await _fieldsLeftUnset(
          candidate.path,
          type,
          removed,
        );
        if (fields.isNotEmpty) {
          kept[candidate] = _hintFor(fields);
        }
      }
    }
    _hints.addAll(kept);
    return kept.isEmpty
        ? null
        : {
            for (final MapEntry(key: finding, value: i) in candidateOf.entries)
              if (!kept.containsKey(candidates[i])) finding: i,
          };
  }

  /// Returns the names of the fields of [type] in [path] that would stay
  /// without a value once `--remove` deletes [removed]. A generative
  /// constructor that stays sets them all; a `factory` sets none.
  Future<List<String>> _fieldsLeftUnset(
    String path,
    Outline type,
    DeadSpans removed,
  ) async {
    bool stays(Outline member) =>
        member.element.range?.start.let(
          (name) => !removed.covers(path, name),
        ) ??
        true;
    if (type.children.any(
      (member) =>
          member.element.kind == .constructor &&
          !_sources.isFactory(path, member) &&
          stays(member),
    )) {
      return const [];
    }
    return [
      for (final (:field, :isFinal) in _sources.fieldsWithoutValue(path, type))
        if (stays(field) &&
            (isFinal || !await _signatures.isNullable(path, field.element)))
          field.element.name,
    ];
  }

  static String _hintFor(List<String> fields) =>
      'the class needs a constructor that sets '
      '${fields.map((name) => '`$name`').join(', ')}; give each such field an '
      'initializer or make it `late`, and `--remove` deletes this one';
}
