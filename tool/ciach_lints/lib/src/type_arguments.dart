/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/type.dart';

/// Whether [node] is a call that infers its type arguments, and so may take
/// them from the type that the context expects: `f(x)` for `T f<T>(T value)`,
/// and `Box(x)` or `.new(x)` for a generic class `Box`. A call that names its
/// type arguments, or has none to infer, doesn't. A node that isn't a call,
/// such as an annotation, is taken to infer them.
bool infersTypeArguments(AstNode? node) => switch (node) {
  // A constructor call infers the type arguments of its class, which
  // `typeArgumentTypes` doesn't list for a dot shorthand.
  InstanceCreationExpression(
    constructorName: ConstructorName(type: NamedType(typeArguments: null)),
    :final staticType,
  ) ||
  DotShorthandConstructorInvocation(
    :final staticType,
  ) => staticType is! InterfaceType || staticType.typeArguments.isNotEmpty,
  InvocationExpression(typeArguments: null, :final typeArgumentTypes) =>
    typeArgumentTypes?.isNotEmpty ?? true,
  InvocationExpression() ||
  InstanceCreationExpression() ||
  SuperConstructorInvocation() ||
  RedirectingConstructorInvocation() => false,
  _ => true,
};

/// The type of the parameter that [node] is all of an argument for, or `null`
/// when it isn't an argument. The parameter type of a call that infers type
/// arguments depends on the argument, so it is `null` too.
DartType? parameterTypeOf(Expression node) => switch (node.parent) {
  ArgumentList(:final parent) when !infersTypeArguments(parent) =>
    node.correspondingParameter?.type,
  NamedArgument(
    parent: ArgumentList(:final parent),
    :final correspondingParameter,
  )
      when !infersTypeArguments(parent) =>
    correspondingParameter?.type,
  _ => null,
};
