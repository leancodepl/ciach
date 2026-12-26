/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:analysis_server_plugin/edit/dart/dart_fix_kind_priority.dart';
import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/error/error.dart';
import 'package:analyzer_plugin/utilities/fixes/fixes.dart';
import 'package:analyzer_plugin/utilities/range_factory.dart';
import 'package:ciach_lints/src/library_of.dart';
import 'package:ciach_lints/src/loop_conditions.dart';
import 'package:ciach_lints/src/replacement_fix.dart';
import 'package:ciach_lints/src/source_text.dart';

/// Flags a negated `any`, `every` or `none` on an `Iterable`, and a call of
/// `any`, `every`, `none`, `where` or `whereNot` whose predicate negates its
/// result, when another of these methods says the same with fewer negations:
/// `xs.none(f)` for `!xs.any(f)`, `xs.whereNot(f)` for
/// `xs.where((x) => !f(x))`, `!xs.every(f)` for `xs.any((x) => !f(x))`.
/// `none` and `whereNot` come from `package:collection`.
class AvoidNegatedIterablePredicates() extends AnalysisRule {
  this : super(name: code.lowerCaseName, description: code.problemMessage);

  static const code = LintCode(
    'avoid_negated_iterable_predicates',
    "'{0}' says the same with fewer negations.",
    correctionMessage: "Try replacing it with '{0}'.",
    severity: .WARNING,
  );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    final visitor = _Visitor(this, context);
    registry
      ..addPrefixExpression(this, visitor)
      ..addMethodInvocation(this, visitor);
  }
}

class _Visitor(final AnalysisRule rule, final RuleContext context)
    extends SimpleAstVisitor<void> {
  @override
  void visitPrefixExpression(PrefixExpression node) => _check(node);

  @override
  void visitMethodInvocation(MethodInvocation node) => _check(node);

  void _check(Expression node) {
    if (context.currentUnit case final unit?) {
      if (fewerNegations(node, unit.content) case final rewrite?) {
        rule.reportAtNode(node, arguments: [rewrite.code]);
      }
    }
  }
}

/// Replaces the flagged call with the one that has fewer negations.
class RemoveNegation({required super.context}) extends ReplacementFix {
  @override
  FixKind get fixKind => const .new(
    'ciach_lints.fix.removeNegation',
    DartFixKindPriority.standard,
    "Replace with '{0}'",
  );

  @override
  late final replacement = switch (node) {
    final Expression expression => fewerNegations(
      expression,
      unitResult.content,
    ),
    _ => null,
  };
}

/// The replacement of [node], a `!` before a call or a call, that says the
/// same with fewer negations, or `null` when it has no negation to remove.
/// [content] is the file's text.
Replacement? fewerNegations(Expression node, String content) {
  final (negated, call) = switch (node) {
    PrefixExpression(operator: Token(type: .BANG), :final operand) => (
      true,
      operand.unParenthesized,
    ),
    // A call under a `!` is rewritten together with the `!`.
    MethodInvocation() when _negationOf(node) == null => (false, node),
    _ => (false, null),
  };
  if (call is! MethodInvocation || call.typeArguments != null) {
    return null;
  }
  final MethodInvocation(:target, :methodName, :operator, :argumentList) = call;
  final targetType = target?.staticType;
  final LibraryElement(:typeSystem, :typeProvider) = libraryOf(node);
  if (target == null ||
      targetType == null ||
      !typeSystem.isSubtypeOf(
        typeSystem.promoteToNonNull(targetType),
        typeProvider.iterableDynamicType,
      )) {
    return null;
  }
  if (argumentList.arguments case [final Expression argument]) {
    final predicate = _withoutNegation(argument, content);
    final rewritten = _rewritten(
      methodName.name,
      negated: negated,
      predicateNegated: predicate != null,
    );
    if (rewritten == null) {
      return null;
    }
    final (:method, :negate) = rewritten;
    final argumentCode = predicate ?? sourceOf(argument, content);
    final callCode =
        '${sourceOf(target, content)}${operator?.lexeme ?? '.'}$method($argumentCode)';
    final code = switch ((negate, negated)) {
      (true, false) when _isTarget(node) => '(!$callCode)',
      (true, _) => '!$callCode',
      (false, _) => callCode,
    };
    return .new(
      range: range.node(node),
      code: code,
      import: method == 'none' || method == 'whereNot'
          ? collectionLibrary
          : null,
    );
  }
  return null;
}

/// The `!` that applies to [node], through any parentheses, or `null`.
PrefixExpression? _negationOf(Expression node) => switch (node.parent) {
  final ParenthesizedExpression parent => _negationOf(parent),
  final PrefixExpression parent when parent.operator.type == .BANG => parent,
  _ => null,
};

/// Whether [node] is the target of a call, an access or an index, where a
/// `!` before it would apply to the whole expression.
bool _isTarget(Expression node) => switch (node.parent) {
  MethodInvocation(:final target) ||
  PropertyAccess(:final target) ||
  IndexExpression(:final target) => target == node,
  PostfixExpression() || FunctionExpressionInvocation() => true,
  _ => false,
};

/// The method that says what `[negated] xs.method(p)` says, with `p`
/// negated when [predicateNegated], and whether it is negated itself; `null`
/// when no method says it with fewer negations.
({String method, bool negate})? _rewritten(
  String method, {
  required bool negated,
  required bool predicateNegated,
}) => switch ((method, negated, predicateNegated)) {
  ('any', true, false) => (method: 'none', negate: false),
  ('none', true, false) => (method: 'any', negate: false),
  ('any', false, true) => (method: 'every', negate: true),
  ('every', false, true) => (method: 'none', negate: false),
  ('none', false, true) ||
  ('any', true, true) => (method: 'every', negate: false),
  ('every', true, true) => (method: 'any', negate: false),
  ('none', true, true) => (method: 'every', negate: true),
  ('where', false, true) => (method: 'whereNot', negate: false),
  ('whereNot', false, true) => (method: 'where', negate: false),
  _ => null,
};

/// The code of `(x) => e` when [argument] is `(x) => !e`, or of the tear-off
/// that does the same, and `null` for any other [argument].
String? _withoutNegation(Expression argument, String content) {
  if (argument case FunctionExpression(
    typeParameters: null,
    parameters: FormalParameterList(
          parameters: [
            RegularFormalParameter(
              declaredFragment: FormalParameterFragment(
                element: final variable,
              ),
              isRequiredPositional: true,
              functionTypedSuffix: null,
            ),
          ],
        ) &&
        final parameters,
    body: ExpressionFunctionBody(
      expression: PrefixExpression(
        operator: Token(type: .BANG),
        :final operand,
      ),
    ),
  )) {
    return tearOffOf(operand, variable, content) ??
        '${sourceOf(parameters, content)} => ${sourceOf(operand, content)}';
  }
  return null;
}
