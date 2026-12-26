/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:ciach/src/conventions/resolved_declaration.dart';
import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:pro_lsp/pro_lsp.dart';

/// A symbol as the server reports it; the shape is irrelevant to the rules.
DocumentSymbol symbol(String name, {SymbolKind kind = .function}) {
  const range = Range(
    start: .new(line: 0, character: 0),
    end: .new(line: 0, character: 0),
  );
  return .new(name: name, kind: kind, range: range, selectionRange: range);
}

/// [symbol] in the file at [path], inside [container].
ResolvedDeclaration declarationAt(
  String path,
  DocumentSymbol symbol,
  String? container, {
  bool inEnum = false,
  List<AnnotationClass> annotationClasses = const [],
}) => .new(
  relativePath: path,
  symbol: symbol,
  container: container,
  inEnum: inEnum,
  annotationClasses: annotationClasses,
);

/// The member called [name] of a class, with [keywords] before its name.
ResolvedDeclaration member(
  String name,
  SymbolKind kind, {
  List<String> keywords = const [],
}) => .new(
  relativePath: 'lib/a.dart',
  symbol: symbol(name, kind: kind),
  container: 'Container',
  tokensBeforeName: keywordTokens(keywords),
);

/// The tokens of [keywords].
List<SemanticToken> keywordTokens(Iterable<String> keywords) => [
  for (final keyword in keywords) token('keyword', keyword),
];

/// A token whose position is irrelevant to the rules.
SemanticToken token(
  String type,
  String text, {
  Set<String> modifiers = const {},
}) => .new(
  line: 0,
  character: 0,
  length: text.length,
  type: type,
  modifiers: modifiers,
  text: text,
);
