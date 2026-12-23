/*
 * AI-Provenance:
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/conventions/conditional_imports.dart';
import 'package:ciach/src/fetch/cross_library_refs.dart';
import 'package:ciach/src/fetch/dynamic_uses.dart';
import 'package:ciach/src/fetch/hierarchy_lookup.dart';
import 'package:ciach/src/fetch/reference_fetch.dart';
import 'package:ciach/src/lsp/exceptions.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/lsp/problems.dart';
import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/settle/dead_spans.dart';
import 'package:ciach/src/settle/verdict.dart';
import 'package:ciach/src/source/directives.dart';
import 'package:ciach/src/source/field_references.dart';
import 'package:ciach/src/source/reference_kinds.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:ciach/src/source/syntax_rules.dart';
import 'package:ciach/src/util/cached_map.dart';
import 'package:ciach/src/util/concurrency.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:ciach/src/workspace/packages.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location, SymbolKind;

const _uncheckedField =
    'Could not check whether anything reads this field; it is not reported.';

/// The finding for a field that code sets but never reads, with the references
/// that set it.
typedef NeverReadField = ({UnusedDeclaration finding, Set<Location> setters});

/// A field with the references that count as its uses.
typedef _Field = ({Candidate candidate, List<Location> refs});

/// Finds the fields that code sets but never reads. Copying a field into the
/// same field of another object, as `copyWith` does, is no read.
///
/// A field is left out when something that ciach can't see may read it: native
/// code, a caller of a member that the field implements or overrides, a use
/// through `dynamic`, a code generator that reads an annotation, or a part of
/// its library that isn't generated yet.
final class NeverReadFields {
  NeverReadFields({
    required SourceIndex sources,
    required ReferenceFetch fetch,
    required Verdict verdict,
    required ConditionalImports conditionalImports,
    required int concurrency,
  }) : _sources = sources,
       _fetch = fetch,
       _verdict = verdict,
       _conditionalImports = conditionalImports,
       _concurrency = concurrency;

  static const hint = 'set but never read';

  final SourceIndex _sources;
  final ReferenceFetch _fetch;
  final Verdict _verdict;
  final ConditionalImports _conditionalImports;
  final int _concurrency;

  final _packages = PackageResolver();

  /// Whether a part of the library that the file at a path belongs to doesn't
  /// exist, or the library can't be found.
  late final _lacksPart = CachedMap<String, bool>(
    (path) =>
        libraryOf(path, _packages)?.let(
          (library) => filesOfLibrary(
            library,
            _packages,
          ).any((file) => !File(file).existsSync()),
        ) ??
        true,
  );

  /// Returns the fields among [candidates] that are never read, given the
  /// references of each one in [refsByCandidate]. The findings are
  /// report-only.
  ///
  /// A field that [reported] covers is left out, alone or as part of its type.
  /// References in [deadSpans] don't count. The references of the [probed]
  /// candidates may be incomplete, so they are fetched again.
  Future<List<NeverReadField>> among(
    LspClient client,
    List<Candidate> candidates,
    List<List<Location>> refsByCandidate, {
    required List<UnusedDeclaration> reported,
    required DeadSpans deadSpans,
    required Set<Candidate> probed,
    required DynamicUses dynamicUses,
    required String rootPath,
  }) async {
    final reportedSpans = DeadSpans.of(
      reported,
      rootPath,
      withReportOnly: true,
    );
    List<Location> uses(List<Location> refs) => refs
        .whereNot(
          (ref) =>
              _sources.isDocReference(ref) ||
              deadSpans.covers(SourceIndex.pathOf(ref.uri), ref.range.start),
        )
        .toList();
    final unread = await _withoutReads(client, [
      for (final (i, candidate) in candidates.indexed)
        if (_isCheckable(candidate) &&
            !reportedSpans.covers(
              candidate.path,
              candidate.symbol.selectionRange.start,
            ))
          (candidate: candidate, refs: uses(refsByCandidate[i])),
    ]);
    final (unsure, sure) = (
      unread.where((field) => probed.contains(field.candidate)).toList(),
      unread.whereNot((field) => probed.contains(field.candidate)),
    );
    final fetched = await _fetch.references(
      client,
      [for (final field in unsure) field.candidate],
      totalFiles: unsure.map((field) => field.candidate.path).toSet().length,
      rootPath: rootPath,
    );
    await _fetch.semanticTokensFor(client, fetched.refs);
    final fields = [
      ...sure,
      ...await _withoutReads(client, [
        for (final (i, candidate) in fetched.checked.indexed)
          (candidate: candidate, refs: uses(fetched.refs[i])),
      ]),
    ];
    final annotations = _AnnotationTypes(client, _sources, _fetch);
    final hierarchies = HierarchyLookup(client);
    final hidden = await mapPooled(
      fields,
      _concurrency,
      (field) =>
          _mayHaveHiddenRead(field, hierarchies, annotations, dynamicUses),
    );
    final visible = [
      for (final (i, field) in fields.indexed)
        if (!hidden[i]) field,
    ];
    // The reference search of some SDKs misses uses, so look for reads that it
    // didn't report.
    final missed = await CrossLibraryReferences.resolve(
      client: client,
      sources: _sources,
      candidates: [for (final field in visible) field.candidate],
      emptyRefNames: {for (final field in visible) field.candidate.symbol.name},
      reportedRefs: refsByCandidate.flattened.followedBy(
        fetched.refs.flattened,
      ),
      concurrency: _concurrency,
    );
    return [
      for (final field in visible)
        if (!missed.isRecovered(field.candidate))
          (
            finding: _verdict.finding(
              field.candidate,
              rootPath,
              removalBlocked: true,
              hint: hint,
            ),
            setters: field.refs.where(_sources.setsField).toSet(),
          ),
    ];
  }

  /// Whether [candidate] is a field whose reads are all in Dart code. The
  /// representation of an extension type is no field that can go, and the
  /// callers of a conditional import resolve to one of its variants, so the
  /// others lack references. So do the fields of a library that names a part
  /// that doesn't exist, such as a `.g.dart` file that isn't generated yet.
  bool _isCheckable(Candidate candidate) =>
      candidate.reportedKind == .field &&
      candidate.container != null &&
      candidate.containerOutline?.element.kind != .extensionType &&
      !_conditionalImports.contains(candidate.path) &&
      !_lacksPart[candidate.path];

  /// Returns the [fields] that code sets and never reads, as far as their
  /// references show.
  Future<List<_Field>> _withoutReads(
    LspClient client,
    List<_Field> fields,
  ) async {
    final possible = fields
        .where(
          (field) =>
              field.refs.isNotEmpty &&
              field.refs.every(_sources.maySetOrCopyField),
        )
        .toList();
    await _fetch.fetchSelectionRangesAt(client, [
      for (final (:candidate, :refs) in possible) ...[
        (path: candidate.path, position: candidate.symbol.selectionRange.start),
        for (final ref in refs)
          (path: SourceIndex.pathOf(ref.uri), position: ref.range.start),
      ],
    ]);
    return possible.where((field) {
      final setters = field.refs.where(_sources.setsField).toSet();
      return setters.isNotEmpty &&
          !_sources.isExternalField(field.candidate) &&
          field.refs.every(
            (ref) =>
                setters.contains(ref) || _sources.copiesField(ref, setters),
          );
    }).toList();
  }

  /// Whether something that leaves no reference may read [field]. A failed
  /// request counts as yes.
  Future<bool> _mayHaveHiddenRead(
    _Field field,
    HierarchyLookup hierarchies,
    _AnnotationTypes annotations,
    DynamicUses dynamicUses,
  ) async {
    final Candidate(:uri, :path, :symbol, :containerSymbol) = field.candidate;
    final name = symbol.selectionRange;
    final location = Location(uri: '$uri', range: name);
    final type = Location(uri: '$uri', range: containerSymbol!.selectionRange);
    try {
      // A subtype inherits the field itself too.
      return (await hierarchies.relatedTo(
            location,
            .of(symbol),
          )).any((member) => member != location) ||
          await annotations.contains(type) ||
          (!_sources.isStatic(path, symbol) &&
              await dynamicUses.hasUseOf(symbol.name));
    } on LspRequestException catch (e) {
      recordProblem(
        _uncheckedField,
        e,
        path: path,
        position: name.start,
        name: symbol.name,
      );
      return true;
    }
  }
}

/// The types whose instances annotate declarations. A code generator reads the
/// fields of an annotation by their names, which leaves no reference.
final class _AnnotationTypes {
  _AnnotationTypes(this._client, this._sources, this._fetch);

  final LspClient _client;
  final SourceIndex _sources;
  final ReferenceFetch _fetch;

  late final _areInAnnotations = CachedMap<Location, Future<bool>>(_find);

  /// Whether an annotation holds an instance of [type] or of a subtype, as
  /// `@Inject()` and `@Module([Inject()])` do, and `@inject` with
  /// `const inject = Inject();`.
  Future<bool> contains(Location type) => _areInAnnotations[type];

  Future<bool> _find(Location type) async {
    final names = [
      type,
      ...await _client.implementations(.parse(type.uri), type.range.start),
    ];
    for (final name in names.toList()) {
      names.addAll(await _namesInside(name));
    }
    // The constants and type aliases that lead to the type are added on the
    // way, and searched too.
    final seen = names.toSet();
    for (var i = 0; i < names.length; i++) {
      final Location(:uri, :range) = names[i];
      final refs = await _client.references(.parse(uri), range.start);
      await _fetch.semanticTokensFor(_client, [refs]);
      await _fetch.fetchSelectionRangesAt(_client, [
        for (final ref in refs)
          (path: SourceIndex.pathOf(ref.uri), position: ref.range.start),
      ]);
      if (refs.any(_sources.isInAnnotation)) {
        return true;
      }
      for (final ref in refs) {
        if (await _aliasAround(ref) case final alias? when seen.add(alias)) {
          names.add(alias);
        }
      }
    }
    return false;
  }

  /// Returns the constructors and enum values of [type]. A dot shorthand such
  /// as `.app` uses one without naming the type.
  Future<Iterable<Location>> _namesInside(Location type) async =>
      symbolNamedAt(
            await _client.documentSymbol(.parse(type.uri)),
            type.range.start,
          )?.children
          ?.where(
            (member) => const <SymbolKind>{
              .constructor,
              // The kind that the server gives an enum value.
              .enum$,
            }.contains(member.kind),
          )
          .map((member) => .new(uri: type.uri, range: member.selectionRange)) ??
      const [];

  /// Returns the name of the top-level variable, static field or type alias
  /// whose declaration holds [ref], if any.
  Future<Location?> _aliasAround(Location ref) async {
    final position = ref.range.start;
    var symbol = symbolCovering(
      await _client.documentSymbol(.parse(ref.uri)),
      position,
    );
    if (symbol?.children case final members? when members.isNotEmpty) {
      symbol = symbolCovering(members, position);
    }
    if (symbol == null) {
      return null;
    }
    final isAlias =
        const <SymbolKind>{
          .variable,
          .constant,
          .field,
        }.contains(symbol.kind) ||
        (_sources
                .semanticTokens(SourceIndex.pathOf(ref.uri))
                ?.startingAt(symbol.range.start)
                ?.isKeywordNamed('typedef') ??
            false);
    return isAlias ? .new(uri: ref.uri, range: symbol.selectionRange) : null;
  }
}
