/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:test/scaffolding.dart';

/// Starts an analysis server on [root] and waits until it has analyzed the
/// directory. The server stops after the test or, when `setUpAll` calls this,
/// after the last test of the group.
///
/// Write no files to [root] after this: a new file can make the server restart
/// the analysis, because it isn't done starting when it reports that it is
/// idle.
Future<LspClient> startServer(Directory root) async {
  final client = await LspClient.start();
  addTearDown(client.dispose);
  await client.initialize(root.uri);
  await client.waitForAnalysisComplete();
  return client;
}
