/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:collection/collection.dart';
import 'package:path/path.dart' as p;
import 'package:pro_lsp/pro_lsp.dart' show Location, Position;

import 'package_server.dart';
import 'parsed_file.dart';
import 'temp_dir.dart';

/// An analysis server on an empty directory, for sources that are only in
/// memory.
final class AnalysisServer {
  AnalysisServer._(this._root, this.client);

  static Future<AnalysisServer> start() async {
    final root = createTempDir();
    return ._(root, await startServer(root));
  }

  final Directory _root;
  final LspClient client;
  var _files = 0;

  /// Opens [source] as a new file, and returns it with its semantic tokens.
  Future<ParsedFile> open(String source) async {
    // Not written to disk: when the whole suite ran, a later `references`
    // request then sometimes got no answer.
    final file = ParsedFile(
      source,
      path: p.join(_root.path, 'lib${_files++}.dart'),
    );
    client.didOpen(file.uri, source);
    await file.sources.semanticTokensOf(client, file.path);
    return file;
  }

  /// Returns the references to what is declared at [declaration] in [file], in
  /// source order.
  Future<List<Location>> references(
    ParsedFile file,
    Position declaration,
  ) async => (await client.references(
    file.uri,
    declaration,
  )).sortedBy((ref) => file.sources.offsetOf(file.path, ref.range.start)!);
}
