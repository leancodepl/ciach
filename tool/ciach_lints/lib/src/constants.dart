/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/element/element.dart';

/// Whether [expression] is a literal, a negated number, or the name of a
/// constant. Such an expression can be a constant pattern, and evaluating it
/// can't throw or have side effects.
bool isConstant(Expression expression) => switch (expression) {
  BooleanLiteral() ||
  IntegerLiteral() ||
  DoubleLiteral() ||
  NullLiteral() ||
  SimpleStringLiteral() ||
  PrefixExpression(
    operator: Token(type: .MINUS),
    operand: IntegerLiteral() || DoubleLiteral(),
  ) => true,
  SimpleIdentifier(:final element) ||
  PrefixedIdentifier(:final element) ||
  PropertyAccess(
    target: Identifier(),
    propertyName: SimpleIdentifier(:final element),
  ) ||
  DotShorthandPropertyAccess(
    propertyName: SimpleIdentifier(:final element),
  ) => switch (element) {
    PropertyAccessorElement(:final variable) => variable.isConst,
    VariableElement(:final isConst) => isConst,
    _ => false,
  },
  _ => false,
};

/// Whether [expression] is a constant expression, which evaluates to the same
/// value each time.
bool hasConstantValue(Expression expression) =>
    expression.computeConstantValue()?.value != null;
