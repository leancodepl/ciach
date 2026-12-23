/*
 * AI-Provenance:
 *   harness: Claude Code
 */

import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/util/cached_map.dart';
import 'package:ciach/src/util/concurrency.dart';
import 'package:ciach/src/workspace/packages.dart';

/// Finds the names of the members that the files under [rootPath] and
/// [analysisRoot] use on a value of type `dynamic`. The server can't tell which
/// member such a use refers to, so it returns no reference for it.
final class DynamicUses {
  DynamicUses({
    required LspClient client,
    required SourceIndex sources,
    required this.rootPath,
    required this.analysisRoot,
    required int concurrency,
  }) : _client = client,
       _sources = sources,
       _concurrency = concurrency;

  final LspClient _client;
  final SourceIndex _sources;
  final String rootPath;
  final String analysisRoot;
  final int _concurrency;

  late final _analyzedFiles = dartFilesUnder(
    rootPath: rootPath,
    analysisRoot: analysisRoot,
  );

  late final _isUsed = CachedMap<String, Future<bool>>(_find);

  /// Whether one of the files uses a member named [name] through `dynamic`.
  Future<bool> hasUseOf(String name) => _isUsed[name];

  /// The server marks a name that it can't resolve as a `source` token. A file
  /// without tokens is one that the server failed on, so it may use [name].
  Future<bool> _find(String name) async {
    final tokens = await mapPooled(
      _analyzedFiles
          .where((path) => _sources.content(path).contains(name))
          .toList(),
      _concurrency,
      (path) => _sources.semanticTokensOf(_client, path),
    );
    return tokens.any(
      (file) => file.isEmpty || file.any((t) => t.isDynamicUseOf(name)),
    );
  }
}
