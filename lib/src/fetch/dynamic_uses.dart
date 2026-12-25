/*
 * AI-Provenance:
 *   harness: Claude Code
 */

import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/util/cached_map.dart';
import 'package:ciach/src/util/concurrency.dart';

/// Finds the names of the members that some files use on a `dynamic` value. The
/// server returns no reference for such a use.
final class DynamicUses {
  DynamicUses({
    required LspClient client,
    required SourceIndex sources,
    required Set<String> files,
    required int concurrency,
  }) : _client = client,
       _sources = sources,
       _files = files,
       _concurrency = concurrency;

  final LspClient _client;
  final SourceIndex _sources;
  final Set<String> _files;
  final int _concurrency;

  late final _isUsed = CachedMap<String, Future<bool>>(_find);

  /// Whether one of the files uses a member named [name] on a `dynamic` value.
  Future<bool> hasUseOf(String name) => _isUsed[name];

  /// A file whose tokens the server failed to send counts as one that uses
  /// [name].
  Future<bool> _find(String name) async {
    final tokens = await mapPooled(
      _files.where((path) => _sources.content(path).contains(name)).toList(),
      _concurrency,
      (path) => _sources.semanticTokensOf(_client, path),
    );
    return tokens.any(
      (file) => file.isEmpty || file.any((t) => t.isDynamicUseOf(name)),
    );
  }
}
