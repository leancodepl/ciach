/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/precedence.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type_provider.dart';
import 'package:analyzer/dart/element/type_system.dart';
import 'package:ciach_lints/src/name_chains.dart';
import 'package:ciach_lints/src/source_text.dart';
import 'package:collection/collection.dart';

/// The condition `c` of a loop `for (final x in xs)` that tests each element,
/// as in `[for (final x in xs) if (c) x]`, turned into the code of a call such
/// as `xs.where((x) => c)`.
final class LoopCondition._({
  required final LocalVariableElement variable,
  required final String iterable,
  required final String predicate,
  required final String? predicateOfOperand,
}) {
  /// The condition of [loop], whose variable `x` is final and has no type
  /// and whose iterable `xs` is an `Iterable`, or `null` when [loop] awaits,
  /// is another kind of loop, or [condition] has an `await`, which a function
  /// of `x` can't take over. [content] is the file's text.
  static LoopCondition? of(
    ForLoop<AstNode> loop,
    Expression condition,
    TypeSystem typeSystem,
    TypeProvider typeProvider,
    String content,
  ) {
    if (loop
        case ForLoop(
          awaitKeyword: null,
          forLoopParts: ForEachPartsWithDeclaration(
            loopVariable: DeclaredIdentifier(
              isFinal: true,
              type: null,
              :final name,
              declaredFragment: LocalVariableFragment(element: final variable),
            ),
            iterable: final iterable && Expression(staticType: final type?),
          ),
        )
        when typeSystem.isSubtypeOf(type, typeProvider.iterableDynamicType) &&
            tokensFrom(
              condition.beginToken,
              condition.endToken,
            ).none((token) => token.keyword == .AWAIT)) {
      String predicateOf(Expression body) =>
          _tearOff(body, variable, typeSystem, typeProvider, content) ??
          '(${name.lexeme}) => ${sourceOf(body, content)}';

      final iterableCode = sourceOf(iterable, content);
      return ._(
        variable: variable,
        iterable: iterable.precedence < Precedence.postfix
            ? '($iterableCode)'
            : iterableCode,
        predicate: predicateOf(condition),
        predicateOfOperand: switch (condition) {
          PrefixExpression(operator: Token(type: .BANG), :final operand) =>
            predicateOf(operand.unParenthesized),
          _ => null,
        },
      );
    }
    return null;
  }

  /// Whether the condition is a negation `!e`.
  bool get isNegated => predicateOfOperand != null;

  /// Returns `xs.method(p)`, where `p` returns the condition for each element.
  String call(String method) => '$iterable.$method($predicate)';

  /// Returns `xs.method(p)`, where `p` returns `e` for each element of a
  /// negated condition `!e`.
  String callWithoutNegation(String method) =>
      '$iterable.$method($predicateOfOperand)';
}

/// Returns the tear-off of the function that [body] calls when [body] only
/// passes the loop's [variable] to it, as `seen.contains` for
/// `seen.contains(x)`, or `null` otherwise. The tear-off must accept the
/// variable's type and return a `bool`.
String? _tearOff(
  Expression body,
  LocalVariableElement variable,
  TypeSystem typeSystem,
  TypeProvider typeProvider,
  String content,
) {
  if (body
      case MethodInvocation(
        typeArguments: null,
        argumentList: ArgumentList(
          arguments: [
            SimpleIdentifier(
              element: final argument,
              correspondingParameter: FormalParameterElement(:final type),
            ),
          ],
        ),
        :final target,
        :final methodName,
        operator: Token(type: .PERIOD) || null,
        :final staticType,
      )
      when argument == variable &&
          staticType == typeProvider.boolType &&
          typeSystem.isSubtypeOf(variable.type, type) &&
          _isPlainReceiver(target, variable)) {
    return target == null
        ? methodName.name
        : '${sourceOf(target, content)}.${methodName.name}';
  }
  return null;
}

/// Whether a tear-off from [target] evaluates the same as calling through it
/// each time: [target] is absent, `this` or a chain of names that doesn't
/// start with [variable].
bool _isPlainReceiver(Expression? target, LocalVariableElement variable) =>
    switch (target) {
      null || ThisExpression() => true,
      _ => isNameChain(target) && rootOf(target) != variable,
    };
