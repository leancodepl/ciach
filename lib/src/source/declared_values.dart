/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/source/dart_tokens.dart';
import 'package:ciach/src/source/declaration_tokens.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:pro_lsp/pro_lsp.dart' show Position;

/// Returns the token that names the value after the `=` of the typedef or
/// constant named at [name] in [path]: `Plain` in
/// `typedef AliasPlain = Plain;`, `Story` in `const story = Story();` and
/// `held` in `const story = Holder.held;`. Returns `null` when anything but
/// `const`, `new` and an import prefix comes between the `=` and the name,
/// as `[` does in `const stories = [Story()];`. [tokens] are the semantic
/// tokens of [path].
SemanticToken? valueNameAfter(
  SourceIndex sources,
  String path,
  List<SemanticToken> tokens,
  Position name,
) {
  SemanticToken? semanticTokenOf(Token? token) => token?.let(
    (token) => tokens.startingAt(sources.positionOf(path, token.offset)),
  );

  /// The token of the name after [token] and a `.`.
  SemanticToken? memberOf(Token? token) => switch (token?.next) {
    Token(lexeme: '.', :final next) => semanticTokenOf(next),
    _ => null,
  };

  final equals = sources.tokenAt(path, name)?.next?.afterTypeArguments;
  final afterEquals = equals?.lexeme == '=' ? equals?.next : null;
  final first = (afterEquals?.isAny(const {'const', 'new'}) ?? false)
      ? afterEquals?.next
      : afterEquals;
  final hasPrefix = semanticTokenOf(first)?.isImportPrefix ?? false;
  final value = hasPrefix ? first?.next?.next : first;
  // In `Holder.held`, the value is the constant `held`.
  return switch (memberOf(value)) {
    final member? when member.type == 'property' => member,
    _ => semanticTokenOf(value),
  };
}

/// Returns the value of the string literal that is the first argument of the
/// constructor call that [value] names in [path]: `held` for `Story` in
/// `const story = Story<int>('held');` or `Story.dark('held')`. Returns
/// `null` when no call follows [value], as for a typedef, and when the first
/// argument is not a string literal, or has an interpolation.
String? callArgumentAfter(
  SourceIndex sources,
  String path,
  SemanticToken value,
) {
  var next = sources.tokenAt(path, value.start)?.next?.afterTypeArguments;
  if (next?.lexeme == '.') {
    next = next?.next?.next?.afterTypeArguments;
  }
  final first = next?.lexeme == '('
      ? splitAtCommas(next?.inside, areExpressions: true).firstOrNull
      : null;
  final strings = first?.tokens.map((token) => token.stringValue).toList();
  return strings == null || strings.contains(null) ? null : strings.join();
}
