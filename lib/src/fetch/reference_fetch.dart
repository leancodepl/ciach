import 'dart:io';

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/fetch/implicit_calls.dart';
import 'package:ciach/src/fetch/operator_uses.dart';
import 'package:ciach/src/fetch/redirecting_factories.dart';
import 'package:ciach/src/lsp/exceptions.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/lsp/problems.dart';
import 'package:ciach/src/model/finder_options.dart';
import 'package:ciach/src/source/parameters.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:ciach/src/source/syntax_rules.dart';
import 'package:ciach/src/util/concurrency.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:ciach/src/util/log.dart';
import 'package:ciach/src/util/plural.dart';
import 'package:collection/collection.dart';
import 'package:path/path.dart' as p;
import 'package:pro_lsp/pro_lsp.dart' show Location, Position;

final _log = Logger('ciach.finder');

const _uncheckedDeclaration = 'Could not find references; kept.';

const _noSelectionRanges =
    'Could not read the syntax here; review findings before removing.';

/// The candidates whose references the server found, with the references of
/// each one.
typedef FetchedReferences = ({
  List<Candidate> checked,
  List<List<Location>> refs,
});

/// Requests what the verdict needs from the analysis server: each candidate's
/// references, plus the semantic tokens and selection ranges the structural
/// checks read, which it caches in the [SourceIndex].
final class ReferenceFetch {
  ReferenceFetch({required this.options, required SourceIndex sources})
    : _sources = sources;

  final FinderOptions options;
  final SourceIndex _sources;

  /// The types whose references the server failed to find, so that only doc
  /// comments may mention them.
  final uncheckedTypes = <Candidate>[];

  /// The uses in redirecting factories, which the server may not report.
  Map<DeclarationPosition, List<Location>> _redirectUses = const {};

  /// Finds what the redirecting factories in the opened files use, so that
  /// every later request for references includes those uses. [candidates] holds
  /// the type aliases that a factory may name.
  Future<void> findRedirectUses(
    LspClient client,
    List<Candidate> candidates,
  ) async {
    final factories = await factoryConstructors(
      client,
      _sources,
      options.concurrency,
    );
    await fetchSelectionRangesAt(client, [
      for (final (:path, :outline) in factories)
        (path: path, position: _sources.lastTokenOfFactory(path, outline)!),
    ]);
    _redirectUses = await redirectUses(
      client,
      _sources,
      factories: factories,
      candidates: candidates,
      concurrency: options.concurrency,
    );
  }

  /// The references to the name at [position] in [uri], with the uses in
  /// redirecting factories that the server missed.
  Future<List<Location>> _allReferences(
    LspClient client,
    Uri uri,
    Position position,
  ) async => {
    ...await client.references(uri, position),
    ...?_redirectUses[(path: uri.toFilePath(), name: position)],
  }.toList();

  /// Queries `textDocument/references` for every candidate through one global
  /// pool, reporting `[done/total]` progress as each file's last query lands.
  /// A candidate whose request failed is left out, so it is never reported.
  /// The members of such a type are left out too.
  Future<FetchedReferences> references(
    LspClient client,
    List<Candidate> candidates, {
    required int totalFiles,
    required String rootPath,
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
          : await _referencesOf(client, candidate);
      if (remainingPerFile.update(candidate.path, (n) => n - 1) == 0) {
        filesDone++;
        _log.info(
          '[$filesDone/$totalFiles] ${p.relative(candidate.path, from: rootPath)}',
        );
      }
      return refs;
    });

    uncheckedTypes.addAll([
      for (final (i, candidate) in candidates.indexed)
        if (fetched[i] == null && candidate.isType) candidate,
    ]);
    final uncheckedKeys = {for (final type in uncheckedTypes) type.key};
    final checked = <Candidate>[];
    final refs = <List<Location>>[];
    for (final (i, candidate) in candidates.indexed) {
      if (fetched[i] case final candidateRefs?
          when !uncheckedKeys.contains(candidate.containerKey)) {
        checked.add(candidate);
        refs.add(candidateRefs);
      }
    }
    return (checked: checked, refs: refs);
  }

  /// [candidates] and [refs], with the uses that the reference query misses
  /// added: the implicit uses of each `call` method, and the uses of each
  /// operator. An operator whose uses can't be found, such as `==`, is left
  /// out, and so is every `call` method or operator when its lookup fails, so
  /// that they are never reported.
  Future<FetchedReferences> withImplicitUses(
    LspClient client,
    List<Candidate> candidates,
    List<List<Location>> refs, {
    required String analysisRoot,
  }) async {
    final usesOf = {
      ...?await findImplicitCalls(
        client: client,
        sources: _sources,
        calls: candidates.where((c) => c.symbol.isCallMethod).toList(),
        concurrency: options.concurrency,
      ),
      ...?await findOperatorUses(
        client: client,
        sources: _sources,
        operators: candidates.where((c) => c.symbol.isOperator).toList(),
        analysisRoot: analysisRoot,
        concurrency: options.concurrency,
      ),
    };
    // Each lookup has a key for every candidate that it checked.
    final checked = [
      for (final (i, candidate) in candidates.indexed)
        if (!(candidate.symbol.isCallMethod || candidate.symbol.isOperator))
          (candidate, refs[i])
        else if (usesOf[candidate] case final uses?)
          (candidate, [...refs[i], ...uses]),
    ];
    await semanticTokensFor(client, usesOf.values.toList());
    return (
      checked: [for (final (candidate, _) in checked) candidate],
      refs: [for (final (_, candidateRefs) in checked) candidateRefs],
    );
  }

  Future<List<Location>?> _referencesOf(
    LspClient client,
    Candidate candidate,
  ) async {
    final start = candidate.symbol.selectionRange.start;
    try {
      return await _allReferences(client, candidate.uri, start);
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
  Future<void> semanticTokensFor(
    LspClient client,
    List<List<Location>> refsByCandidate,
  ) async {
    final paths = <String>{
      for (final refs in refsByCandidate)
        for (final loc in refs)
          if (!_sources.hasSemanticTokens(SourceIndex.pathOf(loc.uri)))
            SourceIndex.pathOf(loc.uri),
    };
    if (paths.isEmpty) {
      return;
    }
    _log.info(
      'Fetching tokens for ${plural(paths.length, 'referenced file', 'referenced files')}…',
    );
    await mapPooled(
      paths.toList(),
      options.concurrency,
      (path) => _sources.semanticTokensOf(client, path),
    );
  }

  /// Fetches the selection ranges the structural checks need, one request per
  /// file.
  Future<void> selectionRanges(
    LspClient client,
    List<Candidate> candidates,
    List<List<Location>> refsByCandidate,
  ) => fetchSelectionRangesAt(client, [
    for (final (i, candidate) in candidates.indexed)
      ..._probes(candidate, refsByCandidate[i]),
  ]);

  /// Returns the references to the name at [position] in [uri], and fetches
  /// the tokens and the syntax node at each one.
  Future<List<Location>> referencesWithSyntax(
    LspClient client,
    Uri uri,
    Position position,
  ) async {
    final refs = await _allReferences(client, uri, position);
    await semanticTokensFor(client, [refs]);
    await fetchSelectionRangesAt(client, [
      for (final ref in refs)
        (path: SourceIndex.pathOf(ref.uri), position: ref.range.start),
    ]);
    return refs;
  }

  /// Fetches and caches the selection ranges at [positions] not cached yet,
  /// one request per file.
  Future<void> fetchSelectionRangesAt(
    LspClient client,
    Iterable<({String path, Position position})> positions,
  ) => fetchSelectionRanges(client, {
    for (final MapEntry(key: path, value: atPath)
        in positions.groupListsBy((p) => p.path).entries)
      path: {for (final p in atPath) p.position},
  });

  /// Fetches the selection ranges that `argumentsOf` needs for [calls], which
  /// already have the ones at their names.
  Future<void> fetchArguments(LspClient client, List<Location> calls) async {
    // The `)` of each call tells where its arguments are.
    await fetchSelectionRangesAt(client, [
      for (final call in calls)
        if (_sources.closingParenthesisOf(call) case final position?)
          (path: SourceIndex.pathOf(call.uri), position: position),
    ]);
    await fetchSelectionRangesAt(client, [
      for (final call in calls)
        if (_sources.argumentListOf(call) case final arguments?)
          ..._sources.tokenStartsIn(SourceIndex.pathOf(call.uri), arguments),
    ]);
  }

  /// Fetches and caches the selection ranges at [positionsByPath] not cached
  /// yet, one request per file.
  Future<void> fetchSelectionRanges(
    LspClient client,
    Map<String, Set<Position>> positionsByPath,
  ) async {
    final pending = {
      for (final MapEntry(key: path, value: positions)
          in positionsByPath.entries)
        if (positions
                .where((p) => _sources.selectionRangeAt(path, p) == null)
                .toList()
            case final missing when missing.isNotEmpty)
          path: missing,
    };
    if (pending.isEmpty) {
      return;
    }
    _log.info(
      'Fetching syntax nodes in ${plural(pending.length, 'file', 'files')}…',
    );
    await mapPooled(pending.entries.toList(), options.concurrency, (
      entry,
    ) async {
      final MapEntry(key: path, value: missing) = entry;
      await _fetchSelectionRanges(client, path, missing);
    });
  }

  /// The positions in which files whose syntax node the structural checks
  /// need for [candidate] and its [refs].
  Iterable<({String path, Position position})> _probes(
    Candidate candidate,
    List<Location> refs,
  ) sync* {
    final kind = candidate.symbol.kind;
    final isEnumType = kind == .enum$ && !candidate.isEnumValue;
    if (isEnumType || kind == .class$) {
      for (final loc in refs) {
        yield (path: SourceIndex.pathOf(loc.uri), position: loc.range.start);
      }
    }
    if ((kind == .constructor || kind == .field) &&
        candidate.containerOutline != null) {
      yield (
        path: candidate.path,
        position: candidate.symbol.selectionRange.start,
      );
    }
    if (isEnumType) {
      for (final token in _sources.valuesTokensIn(candidate)) {
        yield (path: candidate.path, position: token.start);
      }
    }
  }

  Future<void> _fetchSelectionRanges(
    LspClient client,
    String path,
    List<Position> positions,
  ) async {
    try {
      final ranges = await client.selectionRanges(File(path).uri, positions);
      for (final (i, position) in positions.indexed) {
        if (ranges[i] case final range?) {
          _sources.cacheSelectionRange(path, position, range);
        }
      }
    } on LspRequestException catch (e) {
      // A position with no cached range reads as "not the special shape".
      recordProblem(
        _noSelectionRanges,
        e,
        path: path,
        position: positions.first,
      );
    }
  }
}
