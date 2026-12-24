/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:ciach/src/lsp/exceptions.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location, Position;

/// Returns where the name at [position] in [uri] resolves to. A name that the
/// server can't resolve proves no use, so it resolves to nothing.
Future<List<Location>> definitionOrEmpty(
  LspClient client,
  Uri uri,
  Position position,
) async {
  try {
    return await client.definition(uri, position);
  } on LspRequestException {
    return const [];
  }
}
