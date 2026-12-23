/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:analyzer/dart/element/element.dart';

/// Returns whether [element] is declared in a library of `package:jaspr`.
bool isDeclaredInJaspr(Element element) => switch (element.library?.uri) {
  Uri(scheme: 'package', pathSegments: ['jaspr', ...]) => true,
  _ => false,
};
