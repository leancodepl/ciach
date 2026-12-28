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
/// their references, settle the verdicts. [Ciach] and [DeclarationScanner] wire
/// the stages, and each directory under `lib/src/` holds one part of the work:
///
/// | Directory         | What it holds                                                         |
/// |-------------------|-----------------------------------------------------------------------|
/// | `model/`          | The options a run takes and the findings and results it returns.      |
/// | `workspace/`      | The package on disk: Dart files, pubspecs, directives, public API.    |
/// | `source/`         | Source text and its tokens, as written and from the server.           |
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
import 'package:ciach/src/conventions/conditional_imports.dart';
import 'package:ciach/src/fetch/reference_fetch.dart';
import 'package:ciach/src/lsp/exceptions.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/lsp/problems.dart';
import 'package:ciach/src/lsp/scan_again.dart';
import 'package:ciach/src/model/finder_options.dart';
import 'package:ciach/src/model/finder_result.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/settle/declaration_scanner.dart';
import 'package:ciach/src/settle/never_read_fields.dart';
import 'package:ciach/src/settle/reference_classifier.dart';
import 'package:ciach/src/settle/settled.dart';
import 'package:ciach/src/settle/settler.dart';
import 'package:ciach/src/settle/unneeded_markers.dart';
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
/// For every declaration in the outline that the server publishes, a
/// `textDocument/references` query is issued at the declaration's name, with
/// `includeDeclaration: false`. An empty result means the declaration is unused.
///
/// `Ciach` owns the server session and the pipeline (discover → collect →
/// fetch → settle). [DeclarationScanner] runs the stages after the discovery.
/// Each stage is a collaborator: [CandidateCollector] decides what to check,
/// [ReferenceFetch] asks the server, [Settler] turns the answers into findings
/// with [ReferenceClassifier] deciding used/unused, [Verdict] deciding how a
/// dead candidate is reported, and the `conventions/` rules keeping
/// framework-driven declarations alive.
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

  /// What other packages can import, when exported declarations are left out.
  late final PublicApi? _publicApi = options.exportedPackages.isEmpty
      ? null
      : _exportedApi();

  /// The directory whose references count: [FinderOptions.analysisRootPath], or
  /// its default when it is `null`. Absolute and normalized.
  late final String analysisRoot =
      options.analysisRootPath ?? defaultAnalysisRoot(options.rootPath);

  /// The Dart files under the analysis root, also those that aren't scanned.
  late final _dartFiles = dartFilesUnder(
    rootPath: options.rootPath,
    analysisRoot: analysisRoot,
  );

  /// The variants of the conditional imports under the analysis root.
  late final _conditionalImports = ConditionalImports.scan(_dartFiles);

  /// Runs the analysis and returns the declarations that are never referenced.
  ///
  /// Throws an [ArgumentError] if [FinderOptions.analysisRootPath] does not
  /// contain [FinderOptions.rootPath]; widening to a directory beside the
  /// scanned one would drop references rather than add them.
  ///
  /// Throws an [AnalysisRestartedException] if the analysis server restarts its
  /// analysis during the scan and during both scans that replace it.
  Future<FinderResult> run() {
    final stopwatch = Stopwatch()..start();
    return scanAgainAfterRestart(() {
      final problems = ProblemCollector(options.rootPath);
      // A [Ciach] caches answers of the server, so each scan needs a new one.
      return problems.collect(() => Ciach(options)._run(problems, stopwatch));
    });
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

  Future<FinderResult> _run(
    ProblemCollector problems,
    Stopwatch stopwatch,
  ) async {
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
      notePathDependents(rootPath: rootPath, analysisRoot: analysisRoot);
    }

    _log.info('Starting Dart analysis server…');
    final client = await LspClient.start(
      dartExecutable: options.dartExecutable,
    );

    final Settled settled;
    final List<UnusedDeclaration> parameters;
    final int declarationsChecked;
    final List<String> unneeded;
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
          ...editsWithPath(
            rootPath: rootPath,
            analysisRoot: analysisRoot,
            dartFiles: _dartFiles,
          ),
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
      await _analyzeDotDirs(client, opened);
      empty = _emptyFiles();

      final scanner = DeclarationScanner(
        client: client,
        files: files,
        opened: opened,
        dartFiles: _dartFiles,
        publicApi: _publicApi,
        conditionalImports: _conditionalImports,
        sources: _sources,
        concurrency: options.concurrency,
        analysisRoot: analysisRoot,
      );
      final scan = await scanner.scan(options, _sources);
      scan.collector.reportSkipped();
      settled = scan.settled;
      parameters = scan.parameters;
      declarationsChecked = scan.checked.length;
      await client.checkAnalysisNotRestarted();
      unneeded = await _unneededMarkers(
        scanner,
        scan,
        problems,
        ignoredFiles: discovered.ignored.where(opened.contains).toList(),
        client: client,
      );
    } finally {
      await client.dispose();
    }
    unneeded.forEach(_log.warning);

    return .new(
      unused: [
        ...settled.unused,
        ...withParameters(settled.neverRead, parameters, rootPath),
      ].sorted(compareByLocation),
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

  /// Returns a warning for each marker that is not needed. [scan] is the scan
  /// with the markers, and [ignoredFiles] are the files that a marker keeps.
  /// Returns none when the server fails, because the findings of [scan] are
  /// worth more than the warnings.
  Future<List<String>> _unneededMarkers(
    DeclarationScanner scanner,
    DeclarationScan scan,
    ProblemCollector problems, {
    required List<String> ignoredFiles,
    required LspClient client,
  }) async {
    // A failed request can hide the finding that a marker prevents.
    if (problems.problems.isNotEmpty) {
      return const [];
    }
    final ownProblems = ProblemCollector(options.rootPath);
    try {
      final warnings = await ownProblems.collect(
        () => UnneededMarkers(
          scanner: scanner,
          options: options,
          sources: _sources,
        ).warnings(scan.collector.keptByMarkers, ignoredFiles: ignoredFiles),
      );
      await client.checkAnalysisNotRestarted();
      return ownProblems.problems.isEmpty ? warnings : const [];
    } on UnansweredRequestException catch (e) {
      _log.info('Stopped checking the markers: $e');
    } on AnalysisServerExitedException catch (e) {
      _log.info('Stopped checking the markers: $e');
    }
    return const [];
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

  /// Makes the server analyze the files among [_dartFiles] that are in a dot
  /// directory of the [analysisRoot]. The server finds no uses in such a file
  /// until a request makes it analyze the file. The uses in an excluded file
  /// don't count. Under the scanned path, a file that is not among the [opened]
  /// ones is excluded.
  Future<void> _analyzeDotDirs(LspClient client, Set<String> opened) {
    final isExcluded = excludedBy(options);
    return mapPooled(
      _dartFiles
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
    _sources.cacheContent(path, content);
    if (checkEmpty && isDirectiveOnly(_sources.tokens(path))) {
      _directiveOnly.add(path);
    }
    return true;
  }
}
