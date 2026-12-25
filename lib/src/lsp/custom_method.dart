/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:pro_lsp/pro_lsp.dart' show LSPMethod;

/// Minimal [LSPMethod] implementation for a custom (non-spec) method,
/// identified purely by its wire name.
class CustomMethod implements LSPMethod {
  const CustomMethod(this.value);

  @override
  final String value;
}
