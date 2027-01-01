/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:ciach/src/collect/candidate_collector.dart';
import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/collect/exposed_types.dart';
import 'package:ciach/src/conventions/conditional_imports.dart';
import 'package:ciach/src/fetch/candidate_references.dart';
import 'package:ciach/src/fetch/dynamic_uses.dart';
import 'package:ciach/src/fetch/enum_index_reads.dart';
import 'package:ciach/src/fetch/mixin_applications.dart';
import 'package:ciach/src/fetch/primary_constructors.dart';
import 'package:ciach/src/fetch/redirecting_factories.dart';
import 'package:ciach/src/fetch/reference_fetch.dart';
import 'package:ciach/src/lsp/exceptions.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/model/finder_options.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/settle/reference_classifier.dart';
import 'package:ciach/src/settle/settled.dart';
import 'package:ciach/src/settle/settler.dart';
import 'package:ciach/src/settle/unused_parameters.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/util/concurrency.dart';
import 'package:ciach/src/util/log.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:ciach/src/util/plural.dart';
import 'package:ciach/src/workspace/public_api.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location, Position;

final _log = Logger('ciach.finder');

/// What one scan of the declarations finds.
typedef DeclarationScan = ({
  /// What the scan left unchecked, and which markers kept a declaration.
  CandidateCollector collector,

  /// The declarations whose references were checked.
  Set<Candidate> checked,

  /// The functions, methods and constructors whose parameters were checked.
  List<Candidate> parameterOwners,
  Settled settled,
  List<UnusedDeclaration> parameters,
});

/// Collects the declarations in the opened files, fetches their references and
/// settles the verdicts. A second scan reuses most of the answers that the
/// server gave to the first one.
final class DeclarationScanner {
  DeclarationScanner({
    required LspClient client,
    required List<String> files,
    required Set<String> opened,
    required Set<String> dartFiles,
    required PublicApi? publicApi,
    required ConditionalImports conditionalImports,
    required SourceIndex sources,
    required int concurrency,
    required String analysisRoot,
  }) : _client = client,
       _files = files,
       _opened = opened,
       _dartFiles = dartFiles,
       _publicApi = publicApi,
       _conditionalImports = conditionalImports,
       _sources = sources,
       _concurrency = concurrency,
       _analysisRoot = analysisRoot,
       _serverReferences = .new(client);

  final LspClient _client;
  final List<String> _files;
  final Set<String> _opened;
  final Set<String> _dartFiles;
  final PublicApi? _publicApi;
  final ConditionalImports _conditionalImports;
  final SourceIndex _sources;
  final int _concurrency;
  final String _analysisRoot;
  final ServerReferences _serverReferences;

  // What these find doesn't depend on the markers, so the scans share them.
  late final _exposedTypes = ExposedTypes(_client, _sources);
  late final _dynamicUses = DynamicUses(
    client: _client,
    sources: _sources,
    files: _dartFiles,
    concurrency: _concurrency,
  );
  late final _enumIndexReads = EnumIndexReads(
    client: _client,
    sources: _sources,
    analyzedFiles: _dartFiles,
    dynamicUses: _dynamicUses,
    concurrency: _concurrency,
  );

  /// Returns the server's references to the name at [position] in the file at
  /// [path], or `null` when the request fails.
  Future<List<Location>?> referencesTo(String path, Position position) async {
    try {
      return await _serverReferences.to(.file(path), position);
    } on LspRequestException {
      return null;
    }
  }

  /// Creates the collector of the declarations that a scan checks.
  CandidateCollector collector(FinderOptions options, SourceIndex sources) =>
      .new(
        options: options,
        client: _client,
        sources: sources,
        exposedTypes: _exposedTypes,
        publicApi: _publicApi,
        conditionalImports: _conditionalImports,
      );

  /// Runs the scan with the `// ciach:` markers that [sources] reads, also in
  /// [ignoredFiles], which have a `// ciach:ignore-file` marker. The other
  /// files are read while [ignoredFiles] completes.
  Future<DeclarationScan> scan(
    FinderOptions options,
    SourceIndex sources, {
    Future<List<String>>? ignoredFiles,
  }) async {
    final classifier = ReferenceClassifier(
      sources,
      unusedUnionMembers: options.unusedUnionMembers,
    );

    // Phase 1: collect candidate declarations, concurrently.
    _log.info(
      'Collecting declarations from ${plural(_files.length, 'file', 'files')}…',
    );
    final collector = this.collector(options, sources);
    Future<List<List<Candidate>>> collect(List<String> files) => mapPooled(
      files,
      _concurrency,
      (path) => _opened.contains(path)
          ? collector.collect(path)
          : .value(const <Candidate>[]),
    );
    final allCandidates = (await Future.wait([
      collect(_files),
      ?ignoredFiles?.then(collect),
    ])).flattened.flattened.toList();
    final collected = allCandidates
        .where((c) => options.kinds.contains(c.reportedKind))
        .toList();
    final files = [..._files, ...?await ignoredFiles];
    final scannedPaths = files.where(_opened.contains).toSet();
    final mixinApplications = MixinApplications(
      client: _client,
      sources: sources,
      serverReferences: _serverReferences,
      candidates: allCandidates,
      concurrency: _concurrency,
    );
    final redirectingFactories = RedirectingFactories(
      client: _client,
      sources: sources,
      mixinApplications: mixinApplications,
      candidates: allCandidates,
      concurrency: _concurrency,
    );
    final fetch = ReferenceFetch(
      client: _client,
      options: options,
      sources: sources,
      serverReferences: _serverReferences,
      unreportedUses: [
        await redirectingFactories.usesIn(_dartFiles),
        await mixinApplications.usesIn(_dartFiles),
        await PrimaryConstructors(
          client: _client,
          sources: sources,
          candidates: allCandidates,
          concurrency: _concurrency,
        ).usesIn(_dartFiles),
      ],
    );

    // Phase 2: check references for every candidate through a single global
    // pool, so the server stays saturated instead of stalling between files.
    final references = CandidateReferences(
      client: _client,
      sources: sources,
      fetch: fetch,
      publicApi: _publicApi,
      analysisRoot: _analysisRoot,
      concurrency: _concurrency,
    );
    final fetched = await references.of(
      _exposedTypes,
      collected,
      scannedPaths: scannedPaths,
      openedPaths: _opened,
      totalFiles: files.length,
    );
    final withImplicitUses = await fetch.withImplicitUses(
      fetched.refsByCandidate,
      paths: _dartFiles,
      analysisRoot: _analysisRoot,
    );
    final refsByCandidate = _conditionalImports.share(
      withImplicitUses,
      collector.declaredInVariants,
      classifier,
      onDropped: (candidate) => _logDropped(candidate, options.rootPath),
    );

    // Phase 3: settle the verdicts; with `transitive`, in rounds. The fields
    // that code sets but never reads come last.
    final settler = Settler(
      options: options,
      client: _client,
      sources: sources,
      classifier: classifier,
      fetch: fetch,
      conditionalImports: _conditionalImports,
      dynamicUses: _dynamicUses,
      enumIndexReads: _enumIndexReads,
      superclasses: .new(_client, mixinApplications),
      fetched: .new(refsByCandidate, probed: fetched.probed),
      scannedPaths: scannedPaths,
      analysisRoot: _analysisRoot,
    );
    final settled = await settler.settle();

    // Phase 4: the parameters that the bodies never read, and those that no
    // call passes.
    final unusedParameters = UnusedParameters(
      sources: sources,
      fetch: fetch,
      conditionalImports: _conditionalImports,
      concurrency: _concurrency,
    );
    // With the kind `parameter`, the collector also returns the functions,
    // methods and constructors of the kinds that the options leave out.
    final parameterOwners = options.kinds.contains(parameterKind)
        ? allCandidates.where(unusedParameters.reportsParametersOf).toList()
        : const <Candidate>[];
    final parameters = await unusedParameters.findings(
      _client,
      parameterOwners,
      [...settled.unused, ...settled.docOnly],
      options.rootPath,
      dynamicUses: _dynamicUses,
      scannedPaths: scannedPaths,
    );
    return (
      collector: collector,
      checked: refsByCandidate.keys.toSet(),
      parameterOwners: parameterOwners,
      settled: settled,
      parameters: parameters,
    );
  }

  static void _logDropped(Candidate candidate, String rootPath) => _log.fine(
    'Skipped ${relativePosix(candidate.path, rootPath)}:'
    '${candidate.symbol.selectionRange.start.line + 1} '
    '${candidate.symbol.name}: its namesake in another conditional-import '
    'variant is not checked.',
  );
}
