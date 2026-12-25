/*
 * AI-Provenance:
 *   harness: Claude Code
 */

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/fetch/cross_library_refs.dart';
import 'package:ciach/src/lsp/exceptions.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/lsp/problems.dart';
import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/settle/dead_spans.dart';
import 'package:ciach/src/settle/reference_classifier.dart';
import 'package:ciach/src/settle/removable.dart';
import 'package:ciach/src/settle/verdict.dart';
import 'package:ciach/src/source/clause_entries.dart';
import 'package:ciach/src/source/reference_kinds.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart'
    show Location, Position, TypeHierarchyItem;

/// Keeps the types that only `with` and `implements` clauses name, but that
/// give a class a supertype that code still uses, as `Mid` does in
/// `class Mid implements Base {}` and `class A implements Mid {}` when an `A`
/// is passed as a `Base`.
final class NeededClauseTypes {
  NeededClauseTypes({
    required LspClient client,
    required SourceIndex sources,
    required ReferenceClassifier classifier,
    required Verdict verdict,
    required bool Function(Candidate candidate) lacksReferences,
    required String rootPath,
  }) : _client = client,
       _sources = sources,
       _classifier = classifier,
       _verdict = verdict,
       _lacksReferences = lacksReferences,
       _rootPath = rootPath;

  final LspClient _client;
  final SourceIndex _sources;
  final ReferenceClassifier _classifier;
  final Verdict _verdict;

  /// Whether not all references of a candidate are known, so that it counts as
  /// used.
  final bool Function(Candidate candidate) _lacksReferences;

  final String _rootPath;

  final _kept = <Candidate>{};

  static const _unresolvedSupertypes =
      'Could not resolve the supertypes of a class; the types in its clauses are kept.';

  /// Whether [keepIn] has kept [type].
  bool keeps(Candidate type) => _kept.contains(type);

  /// Keeps each type among the removable findings without which a class would
  /// lose a supertype that is still used, and returns those types.
  /// [candidateOf] maps each finding to its index in [candidates], whose
  /// references are [refsByCandidate] and [crossLib].
  ///
  /// When two types give a class the same supertype, only one is kept.
  Future<Set<Candidate>> keepIn(
    List<Candidate> candidates,
    Map<UnusedDeclaration, int> candidateOf,
    List<List<Location>> refsByCandidate,
    CrossLibraryReferences crossLib,
  ) async {
    final entriesOf = {
      for (final MapEntry(key: finding, value: i) in candidateOf.entries)
        if (_entriesOf(finding) case final entries when entries.isNotEmpty)
          candidates[i]: entries,
    };
    if (entriesOf.isEmpty) {
      return const {};
    }
    final removed = DeadSpans.of(candidateOf.keys, _rootPath);
    final unusedTypes = _unusedTypes(
      candidates,
      refsByCandidate,
      crossLib,
      removed,
    );
    final removedTypes = {
      for (final i in removableIndices(candidateOf))
        if (candidates[i].isType) candidates[i].namePosition,
    };
    final kept = <Candidate>{};
    for (final MapEntry(key: type, value: entries) in entriesOf.entries) {
      if (await _isNeeded(type, entries, removed, removedTypes, unusedTypes)) {
        kept.add(type);
        removedTypes.remove(type.namePosition);
      }
    }
    // The variants of a conditional import can declare the same type, and then
    // one clause entry names them all. It stays when one of them does.
    final keptEntries = {for (final type in kept) ...entriesOf[type]!};
    kept.addAll(
      entriesOf.keys.where(
        (type) => entriesOf[type]!.any(keptEntries.contains),
      ),
    );
    _kept.addAll(kept);
    return kept;
  }

  /// Returns the names of the types among [candidates] that no code outside
  /// [removed] uses, by name or through a member. `a.go()` uses the `Base` that
  /// declares `go`, though it doesn't name `Base`. A type with a member that
  /// isn't a candidate, such as one that `--kinds` leaves out, isn't returned,
  /// because ciach doesn't know the uses of that member.
  Set<DeclarationPosition> _unusedTypes(
    List<Candidate> candidates,
    List<List<Location>> refsByCandidate,
    CrossLibraryReferences crossLib,
    DeadSpans removed,
  ) {
    bool isRemoved(String path, Position position) =>
        removed.ownersOf(path, position).isNotEmpty;
    // A type pattern counts here also with `--also union-members`: whether it
    // matches an object depends on the supertypes of its class.
    final unused = [
      for (final (i, candidate) in candidates.indexed)
        if (!_lacksReferences(candidate) &&
            !_verdict.isExemptToJson(candidate) &&
            crossLib
                .recoveredUsages(candidate)
                .every(
                  (use) => isRemoved(
                    use.path,
                    .new(line: use.line, character: use.character),
                  ),
                ) &&
            _classifier
                .externalRefs(candidate, refsByCandidate[i])
                .every(
                  (ref) =>
                      _sources.isDocReference(ref) ||
                      isRemoved(SourceIndex.pathOf(ref.uri), ref.range.start),
                ))
          candidate,
    ];
    final unusedMembers = unused
        .whereNot((candidate) => candidate.isLocalFunctionOfMember)
        .groupFoldBy<DeclKey?, int>(
          (member) => member.containerKey,
          (count, _) => (count ?? 0) + 1,
        );
    return {
      for (final type in unused)
        if (type.isType &&
            (type.symbol.children?.length ?? 0) ==
                (unusedMembers[type.key] ?? 0))
          type.namePosition,
    };
  }

  /// Returns the positions at which clauses name the type of [finding], which
  /// `--remove` deletes with it.
  List<DeclarationPosition> _entriesOf(UnusedDeclaration finding) => [
    for (final removal in finding.coupledRemovals)
      if (removal.kind == clauseCutKind)
        (
          path: absoluteUnder(removal.filePath, _rootPath),
          name: .new(
            line: removal.range.startLine,
            character: removal.range.startColumn,
          ),
        ),
  ];

  /// Whether a class that names [type] at one of [entries] needs it for a
  /// supertype that isn't in [unusedTypes].
  Future<bool> _isNeeded(
    Candidate type,
    Iterable<DeclarationPosition> entries,
    DeadSpans removed,
    Set<DeclarationPosition> removedTypes,
    Set<DeclarationPosition> unusedTypes,
  ) async {
    try {
      final item = await _itemAt(type.namePosition);
      if (item == null) {
        return true;
      }
      final supertypes = (await _client.allSupertypes(item))
          .whereNot((supertype) => unusedTypes.contains(supertype.position))
          .toList();
      for (final entry in entries) {
        final owner = (
          path: entry.path,
          name: _client
              .cachedOutline(.file(entry.path))!
              .childAt(entry.name)!
              .element
              .range!
              .start,
        );
        if (!removed.covers(owner.path, owner.name) &&
            await _losesOneOf(supertypes, owner, entry, removedTypes)) {
          return true;
        }
      }
      return false;
    } on LspRequestException catch (e) {
      recordProblem(
        _unresolvedSupertypes,
        e,
        path: type.path,
        position: type.symbol.selectionRange.start,
        name: type.symbol.name,
      );
      return true;
    }
  }

  /// Whether the class named at [owner] would lose one of [supertypes] if its clauses no longer named the type at [entry] and the other
  /// [removedTypes].
  Future<bool> _losesOneOf(
    List<TypeHierarchyItem> supertypes,
    DeclarationPosition owner,
    DeclarationPosition entry,
    Set<DeclarationPosition> removedTypes,
  ) async {
    final item = await _itemAt(owner);
    if (item == null) {
      // The server gives no hierarchy for a mixin application class. Its
      // superclass gives it `Object`.
      return supertypes.any((supertype) => supertype.name != 'Object');
    }
    final needed = {for (final supertype in supertypes) supertype.position};
    final left = <DeclarationPosition>{
      for (final direct in await _client.supertypes(item))
        if (!removedTypes.contains(direct.position))
          ...await _withSupertypes(direct),
    };
    if (!left.containsAll(needed)) {
      return true;
    }
    final onTypes = needed.intersection(
      await _onTypesAfter(entry, removedTypes),
    );
    if (onTypes.isEmpty) {
      return false;
    }
    final superclass = await _client.superOf(.file(owner.path), owner.name);
    final fromSuperclass = await superclass?.let(
      (superclass) => _itemAt((
        path: SourceIndex.pathOf(superclass.uri),
        name: superclass.range.start,
      )),
    );
    return fromSuperclass == null ||
        !(await _withSupertypes(fromSuperclass)).containsAll(onTypes);
  }

  /// Returns the supertypes of the mixins with an `on` clause that follow the
  /// type at [entry] in its `with` clause. The superclass or an earlier mixin
  /// has to give the class the types in such a clause, an interface can't.
  Future<Set<DeclarationPosition>> _onTypesAfter(
    DeclarationPosition entry,
    Set<DeclarationPosition> removedTypes,
  ) async {
    final (:path, :name) = entry;
    final clause = _sources.selectionRangeAt(path, name)?.parent?.range;
    if (clause == null ||
        !(_sources
                .semanticTokens(path)
                ?.startingAt(clause.start)
                ?.isKeywordNamed('with') ??
            false)) {
      return const {};
    }
    return {
      for (final later in _sources.namesInClause(path, clause))
        if (name.isBefore(later))
          if (await _itemAt((path: path, name: later)) case final mixin?
              when !removedTypes.contains(mixin.position) &&
                  await _hasOnClause(mixin))
            ...await _withSupertypes(mixin),
    };
  }

  /// Whether [type] may have an `on` clause. Also true for a mixin whose body
  /// has `on` in a `try` statement.
  Future<bool> _hasOnClause(TypeHierarchyItem type) async {
    final tokens = await _sources.semanticTokensOf(_client, type.position.path);
    return tokens.isEmpty ||
        tokens
            .between(type.range.start, type.range.end)
            .any((token) => token.isKeywordNamed('on'));
  }

  Future<TypeHierarchyItem?> _itemAt(DeclarationPosition position) async =>
      (await _client.typeHierarchyItems(
        .file(position.path),
        position.name,
      )).firstOrNull;

  Future<Set<DeclarationPosition>> _withSupertypes(
    TypeHierarchyItem type,
  ) async => {
    type.position,
    for (final supertype in await _client.allSupertypes(type))
      supertype.position,
  };
}

extension on TypeHierarchyItem {
  /// The position of the type's name.
  DeclarationPosition get position =>
      (path: SourceIndex.pathOf(uri), name: selectionRange.start);
}
