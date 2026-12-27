import 'dart:io';

import 'package:ciach/src/collect/annotation_packages.dart';
import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/collect/exposed_types.dart';
import 'package:ciach/src/collect/kept_declarations.dart';
import 'package:ciach/src/collect/resolved_classes.dart';
import 'package:ciach/src/conventions/conditional_imports.dart';
import 'package:ciach/src/conventions/entry_points.dart';
import 'package:ciach/src/conventions/gen_l10n.dart';
import 'package:ciach/src/conventions/resolved_declaration.dart';
import 'package:ciach/src/lsp/exceptions.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/lsp/outline.dart';
import 'package:ciach/src/lsp/problems.dart';
import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/model/finder_options.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/source/ignore_markers.dart';
import 'package:ciach/src/source/parameter_markers.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:ciach/src/source/syntax_rules.dart';
import 'package:ciach/src/util/log.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:ciach/src/workspace/public_api.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Position;

final _log = Logger('ciach.finder');

const _uncollectedFile = 'Could not list declarations; file skipped.';

/// The name of a declaration or a parameter that a marker keeps.
typedef MarkedName = ({
  Position position,
  bool isParameter,

  /// See [Candidate.hasUnnamedUses].
  bool hasUnnamedUses,
});

/// Which declarations get their references checked: every document symbol
/// of a scanned file, less the kinds, visibilities, entry points and
/// conventions the options leave out.
final class CandidateCollector {
  CandidateCollector({
    required this.options,
    required LspClient client,
    required SourceIndex sources,
    required ExposedTypes exposedTypes,
    required PublicApi? publicApi,
    required ConditionalImports conditionalImports,
  }) : _client = client,
       _sources = sources,
       _exposedTypes = exposedTypes,
       _publicApi = publicApi,
       _conditionalImports = conditionalImports;

  final FinderOptions options;
  final LspClient _client;
  final SourceIndex _sources;

  /// Tells which private types of a library a public declaration exposes.
  final ExposedTypes _exposedTypes;

  /// What other packages can import, when exported declarations are left out.
  final PublicApi? _publicApi;

  final ConditionalImports _conditionalImports;

  /// What this run leaves unchecked on purpose, and why.
  late final _entryPoints = EntryPoints(
    options.entryPoints,
    directory: relativePosix(options.rootPath, options.globRootPath),
  );

  late final _resolvedClasses = ResolvedClasses(
    _client,
    _sources,
    _entryPoints,
  );

  late final _annotationPackages = AnnotationPackages(_client, _entryPoints);

  late final _kept = KeptDeclarations(
    _entryPoints,
    _resolvedClasses,
    _annotationPackages,
  );

  /// The pairing names in each conditional-import variant that was read,
  /// candidates or not; see [ConditionalImports.share].
  final declaredInVariants = <String, Set<String>>{};

  /// The markers that kept a declaration or a parameter, by the absolute path
  /// of their file, each with the names that it kept.
  final keptByMarkers = <String, Map<MarkerAt, List<MarkedName>>>{};

  /// One line per declaration kept as an entry point or by a marker, for
  /// `--verbose`.
  void reportSkipped() => _kept.report();

  /// The declarations of the open file [path] worth checking.
  Future<List<Candidate>> collect(String path) async {
    final uri = File(path).uri;
    final tokens = await _sources.semanticTokensOf(_client, path);
    final Outline outline;
    try {
      outline = await _client.outline(uri);
    } on LspRequestException catch (e) {
      recordProblem(_uncollectedFile, e, path: path);
      return const [];
    }
    final symbols = [for (final child in outline.children) child.symbol];
    final relativePath = relativePosix(path, options.rootPath);
    await Future.wait([
      _resolvedClasses.resolve(path, relativePath, tokens, symbols),
      _annotationPackages.resolve(path, relativePath, tokens),
    ]);
    if (_conditionalImports.contains(path)) {
      declaredInVariants[path] = ConditionalImports.pairingNames(symbols);
    }
    final exposed = await _exposedTypes.of(path, outline);
    final markers = _Markers(_sources.ignoreMarkers(path));
    // The whole walk has to run before the filter: it records the entry-point
    // containers the filter drops, and a container comes before its members.
    final candidates = _collect(
      path,
      relativePath,
      outline.children,
      null,
      const [],
      markers,
      exposed,
    ).toList();
    markers.warnAbout(relativePath);
    if (markers.kept.isNotEmpty) {
      keptByMarkers[path] = markers.kept;
    }
    return _kept.withoutContainers(candidates, relativePath).toList();
  }

  /// Returns the declarations worth checking among [outlines] and inside them.
  /// [parent] is the type or extension around [outlines].
  Iterable<Candidate> _collect(
    String path,
    String relativePath,
    List<Outline> outlines,
    Candidate? parent,
    List<KeptMembers> containerMembers,
    _Markers markers,
    Map<String, ExposedMembers> exposedTypes,
  ) sync* {
    final statement = _Statement();
    for (final outline in _declarations(outlines)) {
      final symbol = outline.symbol;
      final (:leadingMetadata, :start) = statement.next(
        outline,
        _sources.leadingMetadata(path, outline),
      );
      final candidate = Candidate(
        path: path,
        symbol: symbol,
        outline: outline,
        parent: parent,
        isInExposedType: switch (exposedTypes[parent?.symbol.name]) {
          .all => true,
          // A value of a type or of its subtype reaches no constructors or
          // static members, so those of a private type stay private unless a
          // type alias names the type.
          .instance =>
            symbol.kind != .constructor && !_sources.isStatic(path, symbol),
          null => false,
        },
        isVisibleForTesting:
            (parent?.isVisibleForTesting ?? false) ||
            _annotationPackages.marksVisibleForTesting(path, leadingMetadata),
      );
      final declaration = _kept.declarationOf(
        relativePath,
        candidate,
        leadingMetadata,
        _sources.tokensBeforeName(path, outline),
      );
      if (_isCandidate(
        candidate,
        declaration,
        containerMembers: containerMembers,
        markers: markers,
        start: start,
      )) {
        yield candidate;
      }
      yield* _collect(
        path,
        relativePath,
        outline.children,
        typeLikeKinds.contains(symbol.kind) ? candidate : parent,
        _kept.keptMembersOf(declaration) ?? containerMembers,
        markers,
        exposedTypes,
      );
    }
  }

  /// The declarations among [outlines].
  ///
  /// A `test(...)` or `group(...)` call is not a declaration, and removing it
  /// would delete the test, so it is replaced by the declarations inside its
  /// closure.
  static Iterable<Outline> _declarations(List<Outline> outlines) sync* {
    for (final outline in outlines) {
      if (outline.element.isDeclaration) {
        yield outline;
      } else {
        yield* _declarations(outline.children);
      }
    }
  }

  /// Whether [candidate] is public and left out: by `--no-public`, or as part
  /// of an API that `exported-packages` leaves out. A private declaration is
  /// never left out, nor is an unnamed extension, its members or a member of
  /// a private type.
  bool _skipsPublic(Candidate candidate) {
    if (candidate.isPrivate) {
      return false;
    }
    final symbol = candidate.symbol;
    return !options.includePublic ||
        (_publicApi?.exposes(
              candidate.path,
              candidate.container ?? symbol.name,
            ) ??
            false);
  }

  /// Returns whether [candidate], which the rules read as [declaration] and
  /// whose doc comment and annotations start on line [start], is checked:
  /// neither kept by one of [markers] nor left out.
  bool _isCandidate(
    Candidate candidate,
    ResolvedDeclaration declaration, {
    required List<KeptMembers> containerMembers,
    required _Markers markers,
    required int start,
  }) {
    if (markers.keeping(candidate, start: start) case final kept?) {
      _kept.byMarker(declaration.relativePath, candidate, kept);
      return false;
    }
    if (candidate.declaresReportableParameters) {
      _noteMarkedParameters(declaration.relativePath, candidate, markers);
    }
    return _shouldConsider(
      candidate,
      declaration,
      containerMembers: containerMembers,
    );
  }

  /// Records the parameters of [function] that some of [markers] keep.
  void _noteMarkedParameters(
    String relativePath,
    Candidate function,
    _Markers markers,
  ) {
    final marked = _sources.parameterMarkers(function.path, function.outline);
    for (final MapEntry(key: parameter, value: keepers) in marked.entries) {
      markers.use(keepers, (
        position: parameter.start,
        isParameter: true,
        hasUnnamedUses: false,
      ));
      _kept.parameterByMarker(relativePath, function, parameter, keepers.first);
    }
  }

  /// Returns whether the references to [candidate] should be checked.
  bool _shouldConsider(
    Candidate candidate,
    ResolvedDeclaration declaration, {
    required List<KeptMembers> containerMembers,
  }) {
    final symbol = candidate.symbol;
    final leadingMetadata = declaration.leadingMetadata;
    // A function, method or constructor of a kind that the options leave out
    // is still collected when its parameters are reported.
    if (!options.kinds.contains(candidate.reportedKind) &&
        !(options.kinds.contains(parameterKind) &&
            candidate.declaresReportableParameters)) {
      return false;
    }
    // Only the messages of a gen-l10n file are checked: removing one from the
    // ARB file leaves the code around them.
    if (translationsOf(candidate, options.translations, options.globRootPath) !=
            null &&
        !isTranslationMessage(candidate)) {
      return false;
    }
    if (_kept.isEntryPoint(declaration, containerMembers)) {
      return false;
    }
    if (symbol.kind == .namespace &&
        !candidate.isExtension &&
        !candidate.isExtensionType) {
      return false;
    }
    if (_skipsPublic(candidate)) {
      return false;
    }
    // Already represented by the header's constructor symbol.
    if (symbol.isPrimaryConstructorBody) {
      return false;
    }

    if (options.skipOverrides &&
        leadingMetadata.any((t) => t.isAnnotationNamed('override'))) {
      return false;
    }
    return true;
  }
}

/// The variable statement that the symbols being collected belong to, for the
/// declarators after the first. It declares fields or top-level variables.
///
/// A variable statement's doc comment, annotations and modifiers sit on its
/// first declarator, so a later one (`b` in `@override final int a, b;`) reads
/// that statement's instead of its own, which are empty. Likewise, a marker
/// above the statement keeps every declarator.
final class _Statement {
  var _metadata = const <SemanticToken>[];
  var _start = 0;

  /// The leading metadata of the declaration [outline], whose own is
  /// [ownMetadata], and the line its statement starts on.
  ({Iterable<SemanticToken> leadingMetadata, int start}) next(
    Outline outline,
    Iterable<SemanticToken> ownMetadata,
  ) {
    final isVariable = const <OutlineKind>{
      .field,
      .topLevelVariable,
    }.contains(outline.element.kind);
    if (isVariable && outline.range.start == outline.codeRange.start) {
      return (leadingMetadata: _metadata, start: _start);
    }
    _metadata = isVariable ? ownMetadata.toList() : const [];
    _start = outline.range.start.line;
    return (leadingMetadata: ownMetadata, start: _start);
  }
}

/// The markers of one file, and which of them kept a declaration.
final class _Markers {
  _Markers(this._markers);

  final IgnoreMarkers _markers;

  /// The names that each marker kept.
  final kept = <MarkerAt, List<MarkedName>>{};

  /// The marker keeping [candidate], which starts on the line [start]; see
  /// [IgnoreMarkers.keeping].
  MarkerAt? keeping(Candidate candidate, {required int start}) {
    if (_markers.isEmpty) {
      return null;
    }
    final name = candidate.symbol.selectionRange.start;
    final keepers = _markers.keepers(start: start, nameLine: name.line);
    use(keepers, (
      position: name,
      isParameter: false,
      hasUnnamedUses: candidate.hasUnnamedUses,
    ));
    return keepers.firstOrNull;
  }

  /// Records that [keepers] kept [name].
  void use(List<MarkerAt> keepers, MarkedName name) {
    for (final marker in keepers) {
      (kept[marker] ??= []).add(name);
    }
  }

  /// Warns about the malformed markers in the file at [relativePath], and
  /// those that kept nothing.
  void warnAbout(String relativePath) {
    final warnings = [
      ..._markers.issues,
      for (final marker in _markers.all)
        if (!kept.containsKey(marker))
          (
            line: marker.line,
            message: switch (marker.marker) {
              ignoreMarker =>
                '`// $ignoreMarker` keeps no declaration: on a line of its own it applies to the declaration on the next line, after code to the one named on its line',
              _ => 'the `// ${marker.marker}` range keeps no declaration',
            },
          ),
    ]..sort((a, b) => a.line.compareTo(b.line));
    for (final (:line, :message) in warnings) {
      _log.warning('$relativePath:${line + 1}: $message.');
    }
  }
}
