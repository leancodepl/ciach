import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/fetch/implicit_calls.dart';
import 'package:ciach/src/fetch/operator_uses.dart';
import 'package:ciach/src/fetch/unsaved_changes.dart';
import 'package:ciach/src/lsp/exceptions.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/lsp/problems.dart';
import 'package:ciach/src/model/finder_options.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:ciach/src/util/cached_map.dart';
import 'package:ciach/src/util/concurrency.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:ciach/src/util/log.dart';
import 'package:ciach/src/util/plural.dart';
import 'package:collection/collection.dart';
import 'package:path/path.dart' as p;
import 'package:pro_lsp/pro_lsp.dart' show Location, Position;

final _log = Logger('ciach.finder');

const _uncheckedDeclaration = 'Could not find references; kept.';

/// The references of each candidate left to check.
final class FetchedCandidates {
  const FetchedCandidates(this.refsByCandidate, {this.probed = const {}});

  static const empty = FetchedCandidates({});

  final Map<Candidate, List<Location>> refsByCandidate;

  /// The candidates whose references are some of their uses, not all.
  final Set<Candidate> probed;
}

/// Requests what the verdict needs from the analysis server: each candidate's
/// references, plus the semantic tokens the structural checks read, which it
/// caches in the [SourceIndex].
final class ReferenceFetch {
  ReferenceFetch({
    required LspClient client,
    required this.options,
    required SourceIndex sources,
    required this.unreportedUses,
  }) : _client = client,
       _sources = sources;

  final LspClient _client;
  final FinderOptions options;
  final SourceIndex _sources;

  /// The types whose references the server failed to find, so that only doc
  /// comments may mention them.
  final uncheckedTypes = <Candidate>[];

  /// The uses in redirecting factories, through mixin application classes and
  /// by primary constructors, which the server may not report. Every request for
  /// references adds them to its result.
  final List<Map<DeclarationPosition, List<Location>>> unreportedUses;

  /// Whether [unreportedUses] has a use of [candidate].
  bool hasUnreportedUse(Candidate candidate) =>
      unreportedUses.any((uses) => uses.containsKey(candidate.namePosition));

  /// The references to the name at [position] in [uri], with [unreportedUses].
  Future<List<Location>> _allReferences(Uri uri, Position position) async => {
    ...await _serverReferences(uri, position),
    for (final uses in unreportedUses)
      ...?uses[(path: uri.toFilePath(), name: position)],
  }.toList();

  /// The server's references to each name, so that later stages don't request
  /// them again. The operator lookup, which sends unsaved changes to the server,
  /// requests its own from [LspClient] instead.
  final _requested = <(Uri, Position), Future<List<Location>>>{};

  Future<List<Location>> _serverReferences(Uri uri, Position position) async {
    final key = (uri, position);
    try {
      return await (_requested[key] ??= _client.references(uri, position));
    } on LspRequestException {
      // A failed request is sent again the next time.
      _requested.remove(key)?.ignore();
      rethrow;
    }
  }

  /// The declarations that the name at a location refers to, or an empty list
  /// when the server can't resolve the name.
  late final definitions = CachedMap<Location, Future<List<Location>>>((
    name,
  ) async {
    try {
      return await _client.definition(.parse(name.uri), name.range.start);
    } on LspRequestException {
      return const [];
    }
  });

  /// Returns the server's full references of [candidates], with the semantic
  /// tokens of the files that they are in cached.
  Future<Map<Candidate, List<Location>>> referencesWithTokensOf(
    List<Candidate> candidates, {
    required int totalFiles,
  }) async {
    _log.info(
      'Checking references for ${plural(candidates.length, 'declaration', 'declarations')}…',
    );
    final fetched = await references(candidates, totalFiles: totalFiles);
    await semanticTokensFor(fetched.values);
    return fetched;
  }

  /// Queries `textDocument/references` for every candidate through one global
  /// pool, reporting `[done/total]` progress as each file's last query lands.
  /// Returns the references of each candidate.
  ///
  /// A candidate whose request failed is left out, so it is never reported.
  /// The members of such a type are left out too.
  Future<Map<Candidate, List<Location>>> references(
    List<Candidate> candidates, {
    required int totalFiles,
  }) async {
    final remainingPerFile = <String, int>{};
    for (final candidate in candidates) {
      remainingPerFile.update(candidate.path, (n) => n + 1, ifAbsent: () => 1);
    }
    var filesDone = totalFiles - remainingPerFile.length;

    final fetched = await mapPooled(candidates, options.concurrency, (
      candidate,
    ) async {
      // The server would answer for an unnamed extension's `on` type. The
      // uses of an operator come from `findOperatorUses` instead.
      final refs = candidate.isUnnamedExtension || candidate.symbol.isOperator
          ? const <Location>[]
          : await _referencesOf(candidate);
      if (remainingPerFile.update(candidate.path, (n) => n - 1) == 0) {
        filesDone++;
        _log.info(
          '[$filesDone/$totalFiles] ${p.relative(candidate.path, from: options.rootPath)}',
        );
      }
      return refs;
    });

    uncheckedTypes.addAll([
      for (final (i, candidate) in candidates.indexed)
        if (fetched[i] == null && candidate.isType) candidate,
    ]);
    final uncheckedKeys = {for (final type in uncheckedTypes) type.key};
    return {
      for (final (i, candidate) in candidates.indexed)
        if (!uncheckedKeys.contains(candidate.containerKey))
          candidate: ?fetched[i],
    };
  }

  /// Returns [refsByCandidate] with the uses added that the reference query
  /// misses: the implicit uses of each `call` method, and the uses of each
  /// operator. A `call` method or an operator whose uses can't be found, such
  /// as `==`, is left out, so that it is never reported. When a lookup fails,
  /// all of its methods or operators are left out.
  Future<Map<Candidate, List<Location>>> withImplicitUses(
    Map<Candidate, List<Location>> refsByCandidate, {
    required Iterable<String> paths,
    required String analysisRoot,
  }) async {
    final candidates = refsByCandidate.keys;
    final usesOf = await withUnsavedChanges(
      _client,
      _sources,
      (changes) async => {
        ...?await findImplicitCalls(
          client: _client,
          sources: _sources,
          changes: changes,
          calls: candidates.where((c) => c.symbol.isCallMethod).toList(),
          referencesTo: _serverReferences,
          analysisRoot: analysisRoot,
          concurrency: options.concurrency,
        ),
        ...?await findOperatorUses(
          client: _client,
          sources: _sources,
          changes: changes,
          operators: candidates.where((c) => c.symbol.isOperator).toList(),
          paths: paths,
          analysisRoot: analysisRoot,
          concurrency: options.concurrency,
        ),
      },
    );
    await semanticTokensFor(usesOf.values);
    // Each lookup has a key for every candidate that it checked.
    return {
      for (final MapEntry(key: candidate, value: refs)
          in refsByCandidate.entries)
        if (!(candidate.symbol.isCallMethod || candidate.symbol.isOperator))
          candidate: refs
        else if (usesOf[candidate] case final uses?)
          candidate: [...refs, ...uses],
    };
  }

  Future<List<Location>?> _referencesOf(Candidate candidate) async {
    final start = candidate.symbol.selectionRange.start;
    try {
      return await _allReferences(candidate.uri, start);
    } on LspRequestException catch (e) {
      final name = candidate.symbol.declarationName(candidate.container);
      recordProblem(
        _uncheckedDeclaration,
        e,
        path: candidate.path,
        position: start,
        name:
            candidate.container?.let((container) => '$container.$name') ?? name,
      );
      return null;
    }
  }

  /// Fetches the semantic tokens of every referenced file that has none yet.
  Future<void> semanticTokensFor(Iterable<List<Location>> refsByDeclaration) =>
      semanticTokensOf({
        for (final refs in refsByDeclaration)
          for (final loc in refs) SourceIndex.pathOf(loc.uri),
      });

  /// Fetches the semantic tokens of each of [files] that has none yet.
  Future<void> semanticTokensOf(Iterable<String> files) async {
    final paths = files.whereNot(_sources.hasSemanticTokens).toSet().toList();
    if (paths.isEmpty) {
      return;
    }
    _log.info(
      'Fetching tokens for ${plural(paths.length, 'referenced file', 'referenced files')}…',
    );
    await mapPooled(
      paths,
      options.concurrency,
      (path) => _sources.semanticTokensOf(_client, path),
    );
  }

  /// Returns the references to the name at [position] in [uri], and fetches
  /// the tokens of the files that they are in.
  Future<List<Location>> referencesWithTokens(
    Uri uri,
    Position position,
  ) async {
    final refs = await _allReferences(uri, position);
    await semanticTokensFor([refs]);
    return refs;
  }
}
