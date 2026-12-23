/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart';

/// Flags a `catch` clause that catches every error, with `on Object` or no
/// `on` clause, when its body never throws and has no comment. A body that
/// throws has a `rethrow`, a `throw` or a call that returns `Never`, such as
/// `Error.throwWithStackTrace`, outside the functions that it declares. A
/// comment in the body says why every error is caught, as in best-effort
/// cleanup.
class AvoidSwallowingCatchAll() extends AnalysisRule {
  this : super(name: code.lowerCaseName, description: code.problemMessage);

  static const code = LintCode(
    'avoid_swallowing_catch_all',
    'This clause catches every error, also a bug, and never rethrows it.',
    correctionMessage:
        'Try catching the exception that the code throws, or rethrowing the '
        'others. When every error must be caught, say why in a comment in the '
        'clause.',
    severity: .WARNING,
  );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    registry.addCatchClause(this, _Visitor(this));
  }
}

class _Visitor(final AnalysisRule rule) extends SimpleAstVisitor<void> {
  @override
  void visitCatchClause(CatchClause node) {
    if (!_catchesEverything(node)) {
      return;
    }
    final throws = _Throws();
    node.body.accept(throws);
    if (!throws.found && !_hasComment(node.body)) {
      final start = (node.onKeyword ?? node.catchKeyword!).offset;
      final end = (node.rightParenthesis ?? node.exceptionType!.endToken).end;
      rule.reportAtOffset(start, end - start);
    }
  }
}

/// Whether [clause] has no `on` clause, or one whose type is `Object` from
/// `dart:core`.
bool _catchesEverything(CatchClause clause) => switch (clause.exceptionType) {
  null => true,
  final type => type.type?.isDartCoreObject ?? false,
};

/// Whether a comment stands anywhere between the braces of [block].
bool _hasComment(Block block) {
  for (
    Token? token = block.leftBracket.next;
    token != null;
    token = token.next
  ) {
    if (token.precedingComments != null) {
      return true;
    }
    if (token == block.rightBracket) {
      return false;
    }
  }
  return false;
}

/// Finds a `throw`, a `rethrow` or a call of type `Never` that runs as part
/// of the visited code, which leaves out the bodies of the functions that it
/// declares.
final class _Throws() extends RecursiveAstVisitor<void> {
  bool found = false;

  @override
  void visitThrowExpression(ThrowExpression node) => found = true;

  @override
  void visitRethrowExpression(RethrowExpression node) => found = true;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    found |= node.staticType?.isBottom ?? false;
    super.visitMethodInvocation(node);
  }

  @override
  void visitFunctionExpressionInvocation(FunctionExpressionInvocation node) {
    found |= node.staticType?.isBottom ?? false;
    super.visitFunctionExpressionInvocation(node);
  }

  // A closure or a local function runs only when it is called, so a `throw`
  // in it doesn't rethrow the caught error.
  @override
  void visitFunctionExpression(FunctionExpression node) {}
}
