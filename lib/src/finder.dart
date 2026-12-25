/*
 * AI-Provenance:
 *   model: claude-opus-4-8
 *   harness: Claude Code
 *   plugins:
 *     - lean-ai-provenance
 *   skills:
 *     - mark-ai-provenance
 */

/// A scan as a pipeline: discover the files, collect the candidates, fetch
/// their references, settle the verdicts. [Ciach] wires the stages, and each
/// directory under `lib/src/` holds one part of the work:
///
/// | Directory         | What it holds                                                         |
/// |-------------------|-----------------------------------------------------------------------|
/// | `model/`          | The options a run takes and the findings and results it returns.      |
/// | `workspace/`      | The package on disk: Dart files, pubspecs, directives, public API.    |
/// | `source/`         | Source text and the server's view of it: tokens, shapes, markers.     |
/// | `lsp/`            | The analysis server session and what can go wrong with it.            |
/// | `conventions/`    | Framework rules that keep declarations alive: Flutter, freezed, l10n. |
/// | `project_config/` | Entry points and generated files read from the project's own config.  |
/// | `collect/`        | Which declarations get checked.                                       |
/// | `fetch/`          | Asking the server for references, and for what it misses.             |
/// | `settle/`         | Turning references into findings.                                     |
/// | `remove/`         | `--remove`: deleting findings and emptied files.                      |
/// | `report/`         | The output formats.                                                   |
/// | `cli/`            | The command line: options, the config file, the console.              |
/// | `util/`           | Small helpers with no knowledge of ciach.                             |
library;

import 'dart:async';
import 'dart:io';

import 'package:ciach/src/collect/candidate_collector.dart';
import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/collect/exposed_types.dart';
import 'package:ciach/src/conventions/conditional_imports.dart';
import 'package:ciach/src/conventions/freezed.dart';
import 'package:ciach/src/fetch/candidate_references.dart';
import 'package:ciach/src/fetch/dynamic_uses.dart';
import 'package:ciach/src/fetch/mixin_applications.dart';
import 'package:ciach/src/fetch/redirecting_factories.dart';
import 'package:ciach/src/fetch/reference_fetch.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/lsp/problems.dart';
import 'package:ciach/src/model/finder_options.dart';
import 'package:ciach/src/model/finder_result.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/settle/never_read_fields.dart';
import 'package:ciach/src/settle/reference_classifier.dart';
import 'package:ciach/src/settle/settled.dart';
import 'package:ciach/src/settle/settler.dart';
import 'package:ciach/src/settle/unused_parameters.dart';
import 'package:ciach/src/settle/verdict.dart';
import 'package:ciach/src/source/directives.dart';
import 'package:ciach/src/source/ignore_markers.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/util/concurrency.dart';
import 'package:ciach/src/util/files.dart';
import 'package:ciach/src/util/log.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:ciach/src/util/plural.dart';
import 'package:ciach/src/workspace/analysis_options.dart';
import 'package:ciach/src/workspace/file_discovery.dart';
import 'package:ciach/src/workspace/packages.dart';
import 'package:ciach/src/workspace/path_dependents.dart';
import 'package:ciach/src/workspace/public_api.dart';
import 'package:ciach/src/workspace/server_cache.dart';
import 'package:collection/collection.dart';
import 'package:path/path.dart' as p;

final _log = Logger('ciach.finder');

/// Finds declarations that are never referenced by driving the Dart analysis
/// server over LSP.
///
/// For every declaration reported by `textDocument/documentSymbol`, a
/// `textDocument/references` query is issued at the declaration's name, with
/// `includeDeclaration: false`. An empty result means the declaration is unused.
///
/// `Ciach` owns the server session and the pipeline (discover → collect →
/// fetch → settle); each stage is a collaborator: [CandidateCollector] decides
/// what to check, [ReferenceFetch] asks the server, [Settler] turns the answers
/// into findings with [ReferenceClassifier] deciding used/unused, [Verdict]
/// deciding how a dead candidate is reported, and the `conventions/` rules
/// keeping framework-driven declarations alive.
///
/// A run logs through `package:logging`, with loggers such as `ciach.finder`
/// and `ciach.lsp`, and never configures the root logger: listen on
/// `Logger.root.onRecord` to see the records.
class Ciach {
  /// Creates a finder that runs with the given [options].
  Ciach(this.options);

  /// The configuration for this run.
  final FinderOptions options;

  /// Lazily-cached source text and tokens for every file touched this run,
  /// shared by the classification and the structural detectors.
  final _sources = SourceIndex();

  /// The candidate files with nothing but directives and comments, as they
  /// are opened.
  final _directiveOnly = <String>[];

  /// Freezed-union tracking, fed as candidates are collected.
  final _freezed = FreezedUnions();

  late final _classifier = ReferenceClassifier(
    _sources,
    unusedUnionMembers: options.unusedUnionMembers,
  );

  /// What other packages can import, when exported declarations are left out.
  late final PublicApi? _publicApi = options.exportedPackages.isEmpty
      ? null
      : _exportedApi();

  /// The directory whose references count: [FinderOptions.analysisRootPath], or
  /// its default when it is `null`. Absolute and normalized.
  late final String analysisRoot =
      options.analysisRootPath ?? defaultAnalysisRoot(options.rootPath);

  /// The variants of the conditional imports under the analysis root.
  late final _conditionalImports = ConditionalImports.scan(
    rootPath: options.rootPath,
    analysisRoot: analysisRoot,
  );

  late final _collector = CandidateCollector(
    options: options,
    sources: _sources,
    freezed: _freezed,
    publicApi: _publicApi,
    conditionalImports: _conditionalImports,
  );

  late final _fetch = ReferenceFetch(options: options, sources: _sources);

  late final _references = CandidateReferences(
    sources: _sources,
    fetch: _fetch,
    publicApi: _publicApi,
    rootPath: options.rootPath,
    concurrency: options.concurrency,
  );

  late final _unusedParameters = UnusedParameters(
    sources: _sources,
    fetch: _fetch,
    conditionalImports: _conditionalImports,
    concurrency: options.concurrency,
  );

  late final _settler = Settler(
    options: options,
    fetch: _fetch,
    conditionalImports: _conditionalImports,
    sources: _sources,
    freezed: _freezed,
    classifier: _classifier,
    verdict: .new(options: options, sources: _sources, classifier: _classifier),
  );

  /// Runs the analysis and returns the declarations that are never referenced.
  ///
  /// Throws an [ArgumentError] if [FinderOptions.analysisRootPath] does not
  /// contain [FinderOptions.rootPath]; widening to a directory beside the
  /// scanned one would drop references rather than add them.
  Future<FinderResult> run() {
    final problems = ProblemCollector(options.rootPath);
    return problems.collect(() => _run(problems));
  }

  /// Notes, for `-v`, the packages outside the [analysisRoot] that depend on
  /// the package at [rootPath] by `path:`: their uses are not counted, so what
  /// only they use is reported as unused. Not a warning, as scanning a
  /// package on its own can be the point; an explicit --analysis-root, even the
  /// package itself, says it is.
  void _notePathDependents(String rootPath) {
    final dependents = pathDependentsOutside(rootPath, analysisRoot);
    if (dependents.isEmpty) {
      return;
    }
    final common = commonAncestor([analysisRoot, ...dependents]);
    _log.config(
      'Not counting uses in ${dependents.map(p.relative).join(', ')}, which depend on this package by `path:`: `--analysis-root ${p.relative(common)}` counts them, `--analysis-root ${p.relative(analysisRoot)}` silences this.',
    );
  }

  /// The API of the packages that [FinderOptions.exportedPackages] match,
  /// each package's verdict logged; `null` when none does.
  PublicApi? _exportedApi() {
    final api = PublicApi.scan(
      options.globRootPath,
      scannedPath: options.rootPath,
      exportedPackages: options.exportedPackages,
    );
    for (final MapEntry(key: dir, value: exported) in api.packages.entries) {
      final name = relativePosix(dir, options.globRootPath);
      final package = name == '.' ? 'The scanned package' : name;
      _log.config(
        exported
            ? '$package is in `exported-packages`: what other packages can import is left out.'
            : '$package is not in `exported-packages`: its API is checked.',
      );
    }
    return api.isEmpty ? null : api;
  }

  Future<FinderResult> _run(ProblemCollector problems) async {
    final stopwatch = Stopwatch()..start();
    final rootPath = options.rootPath;
    if (options.analysisRootPath case final path?
        when !analysisRootContains(path, rootPath)) {
      throw ArgumentError.value(
        path,
        'analysisRootPath',
        'must contain $rootPath',
      );
    }

    final discovered = discoverDartFilesSplit(options);
    final files = discovered.candidates;
    _log.info(
      'Discovered ${plural(files.length, 'Dart file', 'Dart files')} to scan.',
    );
    for (final path in discovered.ignored) {
      _log.fine(
        'Skipped ${relativePosix(path, rootPath)}: marked `// $ignoreFileMarker`.',
      );
    }

    if (files.isEmpty) {
      return .new(
        unused: const [],
        docOnly: const [],
        filesScanned: 0,
        declarationsChecked: 0,
        elapsed: stopwatch.elapsed,
      );
    }

    // Stop before analysis if a package hasn't had `pub get`: its imports
    // wouldn't resolve, so code it uses would be reported as unused. A scan
    // that include globs limit doesn't need the packages that they leave out.
    final unresolved = unresolvedPackages([
      ...files,
      if (options.includeGlobs.isEmpty) ...discovered.inDotDirs,
    ]);
    if (unresolved.isNotEmpty) {
      throw UnresolvedPackagesException([
        for (final package in unresolved) relativePosix(package, rootPath),
      ]);
    }
    if (options.includePublic &&
        options.analysisRootPath == null &&
        _log.isLoggable(.CONFIG)) {
      _notePathDependents(rootPath);
    }

    _log.info('Starting Dart analysis server…');
    final client = await LspClient.start(
      dartExecutable: options.dartExecutable,
    );

    final Settled settled;
    final int declarationsChecked;
    final ({List<String> files, List<String> variants}) empty;
    try {
      if (analysisRoot != rootPath) {
        _log.config(
          'Analyzing within $analysisRoot: references outside the scanned path count.',
        );
      }
      final analysisOptions = analysisOptionsWithoutLints(
        analysisRoot,
        // The uses in a directory that can't be listed don't count, so an
        // analysis root that the user chose must be listed completely. The
        // default one is wider than the scanned path, and must not stop a scan
        // because of a directory outside that path.
        onUnlistable: options.analysisRootPath == null
            ? (e) => recordProblem(usesNotCounted, e, path: e.path!)
            : null,
      );
      if (analysisOptions.isNotEmpty) {
        _log.config('Analyzing without lint rules and analyzer plugins.');
      }
      await client.initialize(
        Directory(analysisRoot).uri,
        unsavedEdits: {
          ...analysisOptions,
          ...editsWithPath(rootPath: rootPath, analysisRoot: analysisRoot),
        },
      );
      _log.info('Waiting for initial analysis to complete…');
      await client.waitForAnalysisComplete();

      // Phase 0: open every file first, so the server analyzes them in one
      // pass and keeps them resident. Generated files and files in dot
      // directories are opened so that uses in them count, but no candidates
      // are collected from them.
      _log.info(
        'Opening ${plural(files.length + discovered.warmOnly.length, 'file', 'files')}…',
      );
      final opened = <String>{
        for (final path in discovered.warmOnly)
          if (_openFile(client, path)) path,
        for (final path in files)
          if (_openFile(client, path, checkEmpty: true)) path,
      };
      _openOtherLibraryFiles(client, files, opened);
      final paths = dartFilesUnder(
        rootPath: rootPath,
        analysisRoot: analysisRoot,
      );
      await _analyzeDotDirs(client, paths, opened);
      empty = _emptyFiles();

      // Phase 1: collect candidate declarations, concurrently.
      _log.info(
        'Collecting declarations from ${plural(files.length, 'file', 'files')}…',
      );
      final exposedTypes = ExposedTypes(client, _sources);
      final perFile = await mapPooled(
        files,
        options.concurrency,
        (path) => opened.contains(path)
            ? _collector.collect(client, exposedTypes, path, rootPath)
            : .value(const <Candidate>[]),
      );
      // With the kind `parameter`, the collector also returns the functions,
      // methods and constructors of the kinds that the options leave out.
      final parameterOwners = options.kinds.contains(parameterKind)
          ? perFile.flattened
                .where(_unusedParameters.reportsParametersOf)
                .toList()
          : const <Candidate>[];
      final collected = perFile.flattened
          .where((c) => options.kinds.contains(c.reportedKind))
          .toList();
      _collector.reportSkipped();
      final scannedPaths = files.where(opened.contains).toSet();
      final allCandidates = perFile.flattened.toList();
      final mixinApplications = MixinApplications(
        client: client,
        sources: _sources,
        candidates: allCandidates,
        concurrency: options.concurrency,
      );
      final redirectingFactories = RedirectingFactories(
        client: client,
        sources: _sources,
        mixinApplications: mixinApplications,
        candidates: allCandidates,
        concurrency: options.concurrency,
      );
      _fetch.unreportedUses = [
        await redirectingFactories.usesIn(paths),
        await mixinApplications.usesIn(paths),
      ];

      // Phase 2: check references for every candidate through a single global
      // pool, so the server stays saturated instead of stalling between files.
      final fetched = await _references.of(
        client,
        exposedTypes,
        collected,
        scannedPaths: scannedPaths,
        totalFiles: files.length,
      );
      final withImplicitUses = await _fetch.withImplicitUses(
        client,
        fetched.candidates,
        fetched.refsByCandidate,
        paths: paths,
        analysisRoot: analysisRoot,
      );
      final (:candidates, :refsByCandidate) = _conditionalImports.share(
        withImplicitUses.checked,
        withImplicitUses.refs,
        _collector.declaredInVariants,
        _classifier,
        onDropped: _logDropped,
      );
      declarationsChecked = candidates.length;
      await _fetch.selectionRanges(client, candidates, refsByCandidate);

      final dynamicUses = DynamicUses(
        client: client,
        sources: _sources,
        files: paths,
        concurrency: options.concurrency,
      );

      // Phase 3: settle the verdicts; with `transitive`, in rounds. The fields
      // that code sets but never reads come last.
      final declarations = await _settler.settle(
        client,
        candidates,
        refsByCandidate,
        scannedPaths: scannedPaths,
        rootPath: rootPath,
        analysisRoot: analysisRoot,
        dynamicUses: dynamicUses,
        enumIndexReads: .new(
          client: client,
          sources: _sources,
          analyzedFiles: paths,
          dynamicUses: dynamicUses,
          concurrency: options.concurrency,
        ),
        superclasses: .new(client, mixinApplications),
        probed: fetched.probed,
      );

      // Phase 4: the parameters that the bodies never read, and those that no
      // call passes.
      final parameters = await _unusedParameters.findings(
        client,
        parameterOwners,
        [...declarations.unused, ...declarations.docOnly],
        rootPath,
        dynamicUses: dynamicUses,
        scannedPaths: scannedPaths,
      );
      settled = (
        unused: [
          ...declarations.unused,
          ...withParameters(declarations.neverRead, parameters, rootPath),
        ].sorted(compareByLocation),
        docOnly: declarations.docOnly,
        testOnly: declarations.testOnly,
        neverRead: declarations.neverRead,
        recovered: declarations.recovered,
        emptied: declarations.emptied,
      );
    } finally {
      await client.dispose();
    }

    stopwatch.stop();
    return .new(
      unused: settled.unused,
      docOnly: settled.docOnly,
      testOnly: settled.testOnly,
      filesScanned: files.length,
      declarationsChecked: declarationsChecked,
      elapsed: stopwatch.elapsed,
      emptyFiles: empty.files,
      emptyVariants: empty.variants,
      recoveredReferences: settled.recovered,
      problems: problems.problems,
      emptiedContainers: settled.emptied,
    );
  }

  /// The empty candidate files, root-relative, with the conditional-import
  /// variants apart. One another package can import is left out.
  ({List<String> files, List<String> variants}) _emptyFiles() {
    final files = <String>[];
    final variants = <String>[];
    for (final path in _directiveOnly) {
      if (_publicApi?.isImportable(path) ?? false) {
        continue;
      }
      (_conditionalImports.contains(path) ? variants : files).add(
        relativePosix(path, options.rootPath),
      );
    }
    if (files.length + variants.length case final count && > 0) {
      _log.fine(
        'Found ${plural(count, 'empty file', 'empty files')}: ${[...files, ...variants].join(', ')}.',
      );
    }
    return (files: files, variants: variants);
  }

  void _logDropped(Candidate candidate) => _log.fine(
    'Skipped ${relativePosix(candidate.path, options.rootPath)}:'
    '${candidate.symbol.selectionRange.start.line + 1} '
    '${candidate.symbol.name}: its namesake in another conditional-import '
    'variant is not checked.',
  );

  /// Opens the files of the libraries of [files] that aren't [opened]. Their
  /// outlines show which private types of a scanned library a public
  /// declaration exposes.
  void _openOtherLibraryFiles(
    LspClient client,
    List<String> files,
    Set<String> opened,
  ) {
    final packages = PackageResolver();
    final libraries = {for (final path in files) ?libraryOf(path, packages)};
    for (final path in {
      for (final library in libraries) ...filesOfLibrary(library, packages),
    }.difference(opened)) {
      _openFile(client, path);
    }
  }

  /// Makes the server analyze the files among [paths] that are in a dot
  /// directory of the [analysisRoot]. The server finds no uses in such a file
  /// until a request makes it analyze the file. The uses in an excluded file
  /// don't count. Under the scanned path, a file that is not among the [opened]
  /// ones is excluded.
  Future<void> _analyzeDotDirs(
    LspClient client,
    Set<String> paths,
    Set<String> opened,
  ) {
    final isExcluded = excludedBy(options);
    return mapPooled(
      paths
          .where((path) => isInDotDir(relativePosix(path, analysisRoot)))
          .where(
            (path) =>
                opened.contains(path) ||
                !p.isWithin(options.rootPath, path) &&
                    !isExcluded(path) &&
                    _openFile(client, path),
          )
          .toList(),
      options.concurrency,
      (path) => _sources.semanticTokensOf(client, path),
    );
  }

  /// Opens [path] in the server, noting it in [_directiveOnly] if [checkEmpty]
  /// and it has nothing but directives. `false` if the file cannot be read.
  bool _openFile(LspClient client, String path, {bool checkEmpty = false}) {
    final content = readSource(
      path,
      onUnreadable: (e) => recordProblem(usesNotCounted, e, path: path),
    );
    if (content == null) {
      return false;
    }
    client.ensureOpen(File(path).uri, content);
    _sources.cacheLines(path, content.split('\n'));
    if (checkEmpty && isDirectiveOnly(content)) {
      _directiveOnly.add(path);
    }
    return true;
  }
}
