/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/element/element.dart';

/// Whether [expression] is a name or a chain of names, such as `items`,
/// `this.items` or `legend.tokenModifiers`, so that reading it twice gives the
/// same value while nothing assigns to it.
bool isNameChain(Expression expression) => switch (expression) {
  SimpleIdentifier() || PrefixedIdentifier() => true,
  PropertyAccess(:final target?, operator: Token(type: .PERIOD)) =>
    target is ThisExpression || isNameChain(target),
  _ => false,
};

/// Returns the element of the first name in [chain], a name chain such as
/// `legend.tokenModifiers`, or `null` for `this`.
Element? rootOf(Expression chain) => switch (chain) {
  SimpleIdentifier(:final element) => element,
  PrefixedIdentifier(:final prefix) => prefix.element,
  PropertyAccess(:final target?) => rootOf(target),
  _ => null,
};
