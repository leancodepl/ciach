/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:analyzer/dart/ast/ast.dart';

/// Returns [name] without its leading underscores, as `items` for `_items`,
/// or `null` when [name] has only underscores, as `__` has.
String? withoutLeadingUnderscores(String name) =>
    _afterUnderscores.firstMatch(name)?.namedGroup('name');

final _afterUnderscores = RegExp('^_*(?<name>[^_].*)');

/// A name for a variable that holds [expression]'s value: the identifier
/// that [expression] ends with, without its leading underscores, as `foo` for
/// `a.foo`, `a._foo()` or `a.foo[0]`, or `null` when that identifier has only
/// underscores.
String? variableNameFor(Expression expression) => switch (expression) {
  SimpleIdentifier(:final name) ||
  PrefixedIdentifier(identifier: SimpleIdentifier(:final name)) ||
  PropertyAccess(propertyName: SimpleIdentifier(:final name)) ||
  MethodInvocation(
    methodName: SimpleIdentifier(:final name),
  ) => withoutLeadingUnderscores(name),
  IndexExpression(:final target?) => variableNameFor(target),
  PostfixExpression(:final operand) => variableNameFor(operand),
  ParenthesizedExpression(:final expression) => variableNameFor(expression),
  _ => null,
};
