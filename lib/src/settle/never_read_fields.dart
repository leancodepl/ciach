/*
 * AI-Provenance:
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/conventions/conditional_imports.dart';
import 'package:ciach/src/fetch/annotation_types.dart';
import 'package:ciach/src/fetch/cross_library_refs.dart';
import 'package:ciach/src/fetch/dynamic_uses.dart';
import 'package:ciach/src/fetch/hierarchy_lookup.dart';
import 'package:ciach/src/fetch/reference_fetch.dart';
import 'package:ciach/src/lsp/exceptions.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/lsp/problems.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/settle/dead_spans.dart';
import 'package:ciach/src/settle/probed_references.dart';
import 'package:ciach/src/settle/verdict.dart';
import 'package:ciach/src/source/directives.dart';
import 'package:ciach/src/source/field_references.dart';
import 'package:ciach/src/source/reference_kinds.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/syntax_rules.dart';
import 'package:ciach/src/util/cached_map.dart';
import 'package:ciach/src/util/concurrency.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:ciach/src/workspace/packages.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location, Range;

const _uncheckedField =
    'Could not check whether anything reads this field; it is not reported.';

/// The finding for a field that code sets but never reads, with the references
/// that set it.
typedef NeverReadField = ({UnusedDeclaration finding, Set<Location> setters});

/// Returns the findings for [fields], and the findings for parameters in
/// [parameters]. A parameter that sets one of [fields], such as `this.x`, or that
/// declares it, such as `final int x` in a primary constructor, is left out: the
/// finding for the field covers it.
List<UnusedDeclaration> withParameters(
  List<NeverReadField> fields,
  List<UnusedDeclaration> parameters,
  String rootPath,
) {
  final covered = {
    for (final (:finding, :setters) in fields) ...[
      (finding.filePath, finding.line, finding.column),
      for (final Location(:uri, range: Range(:start)) in setters)
        (
          relativePosix(SourceIndex.pathOf(uri), rootPath),
          start.line + 1,
          start.character + 1,
        ),
    ],
  };
  return [
    for (final (:finding, setters: _) in fields) finding,
    ...parameters.whereNot(
      (parameter) => covered.contains((
        parameter.filePath,
        parameter.line,
        parameter.column,
      )),
    ),
  ];
}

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

  /// Whether the library that the file at a path belongs to can be found, and
  /// all its parts exist.
  late final _hasAllParts = CachedMap<String, bool>(
    (path) =>
        libraryOf(path, _packages)?.let(
          (library) => filesOfLibrary(
            library,
            _packages,
          ).every((file) => File(file).existsSync()),
        ) ??
        false,
  );

  /// Returns the fields among the candidates of [refsByCandidate] that are
  /// never read. The findings are report-only.
  ///
  /// A field that [reported] covers is left out, alone or as part of its type.
  /// References in [deadSpans] don't count. A field that [probedRefs] holds is
  /// reported only once its full references are fetched.
  Future<List<NeverReadField>> among(
    LspClient client,
    Map<Candidate, List<Location>> refsByCandidate, {
    required List<UnusedDeclaration> reported,
    required DeadSpans deadSpans,
    required ProbedReferences probedRefs,
    required DynamicUses dynamicUses,
    required String rootPath,
  }) async {
    final reportedSpans = DeadSpans.of(
      reported,
      rootPath,
      withReportOnly: true,
    );
    var refs = refsByCandidate;
    var unread = _withoutReads(
      refs,
      deadSpans,
      refs.keys.where(
        (candidate) =>
            _isCheckable(candidate) &&
            !reportedSpans.covers(
              candidate.path,
              candidate.symbol.selectionRange.start,
            ),
      ),
    );
    if (await probedRefs.withFullReferencesOf(refs, unread.keys)
        case final fullRefs?) {
      refs = fullRefs;
      await _fetch.semanticTokensFor([
        for (final field in unread.keys) refs[field]!,
      ]);
      unread = _withoutReads(
        refs,
        deadSpans,
        unread.keys.whereNot(probedRefs.fullReferencesFailed),
      );
    }
    final hierarchies = HierarchyLookup(client);
    final annotations = AnnotationTypes(
      client: client,
      sources: _sources,
      fetch: _fetch,
      hierarchies: hierarchies,
    );
    final fields = unread.keys.toList();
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
      candidates: visible,
      emptyRefNames: {for (final field in visible) field.symbol.name},
      reportedRefs: refs.values.flattened,
      concurrency: _concurrency,
    );
    return [
      for (final field in visible)
        if (!missed.isRecovered(field))
          (
            finding: _verdict.finding(field, removalBlocked: true, hint: hint),
            setters: unread[field]!,
          ),
    ];
  }

  /// Whether [candidate] is a field to which the server can give every
  /// reference. The representation of an extension type is no field that can
  /// go, and the callers of a conditional import resolve to one of its
  /// variants, so the others lack references.
  bool _isCheckable(Candidate candidate) =>
      candidate.reportedKind == .field &&
      candidate.container != null &&
      candidate.containerOutline?.element.kind != .extensionType &&
      !_conditionalImports.contains(candidate.path);

  /// Returns the references that set each of [fields] that code sets and never
  /// reads, as far as the references outside [deadSpans] show.
  Map<Candidate, Set<Location>> _withoutReads(
    Map<Candidate, List<Location>> refsByCandidate,
    DeadSpans deadSpans,
    Iterable<Candidate> fields,
  ) => {
    for (final field in fields)
      if (_settersAmong(
            deadSpans
                .liveAmong(refsByCandidate[field]!)
                .whereNot(_sources.isDocReference),
          )
          case final setters?
          when setters.isNotEmpty && !_sources.isExternalField(field))
        field: setters,
  };

  /// Returns the references of [refs], which are those of one field, that set
  /// it, or `null` when one of the others reads it.
  Set<Location>? _settersAmong(Iterable<Location> refs) {
    final setters = refs.where(_sources.setsField).toSet();
    return refs.every(
          (ref) => setters.contains(ref) || _sources.copiesField(ref, setters),
        )
        ? setters
        : null;
  }

  /// Whether something that leaves no reference may read [field]. That is also
  /// assumed when a request fails, and when the library names a part that
  /// doesn't exist, such as a `.g.dart` file that isn't generated yet.
  Future<bool> _mayHaveHiddenRead(
    Candidate field,
    HierarchyLookup hierarchies,
    AnnotationTypes annotations,
    DynamicUses dynamicUses,
  ) async {
    final Candidate(:uri, :path, :symbol, :containerSymbol) = field;
    final name = symbol.selectionRange;
    final location = Location(uri: '$uri', range: name);
    final type = Location(uri: '$uri', range: containerSymbol!.selectionRange);
    try {
      // A subtype inherits the field itself too.
      return !_hasAllParts[path] ||
          ((await hierarchies.relatedTo(
                location,
                .of(symbol),
              ))?.any((member) => member != location) ??
              true) ||
          await annotations.contains(type) ||
          (_sources.isUsableThroughDynamic(field) &&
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
