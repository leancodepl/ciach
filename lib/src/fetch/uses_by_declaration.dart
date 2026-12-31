/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:ciach/src/collect/candidates.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location;

/// Returns the places in [uses], each of which may use several declarations, by
/// the position of the declaration.
Map<DeclarationPosition, List<Location>> usesByDeclaration(
  Iterable<({Location use, Iterable<DeclarationPosition> declarations})> uses,
) {
  final byDeclaration = <DeclarationPosition, List<Location>>{};
  for (final (:use, :declarations) in uses) {
    for (final declaration in declarations) {
      byDeclaration.putIfAbsent(declaration, () => []).add(use);
    }
  }
  return byDeclaration;
}
