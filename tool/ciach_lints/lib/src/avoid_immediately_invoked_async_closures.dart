/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart';

/// Flags an `async` or `async*` closure that is called where it is written:
/// `() async { … }()` and `(() async { … }).call()`.
class AvoidImmediatelyInvokedAsyncClosures() extends AnalysisRule {
  this : super(name: code.lowerCaseName, description: code.problemMessage);

  static const code = LintCode(
    'avoid_immediately_invoked_async_closures',
    'The asynchronous closure is called where it is written.',
    correctionMessage:
        'Try moving its body into a named function and calling that function.',
    severity: .WARNING,
  );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    final visitor = _Visitor(this);
    registry
      ..addFunctionExpressionInvocation(this, visitor)
      ..addMethodInvocation(this, visitor);
  }
}

class _Visitor(final AnalysisRule rule) extends SimpleAstVisitor<void> {
  @override
  void visitFunctionExpressionInvocation(FunctionExpressionInvocation node) {
    if (_isAsyncClosure(node.function)) {
      rule.reportAtNode(node);
    }
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node
        case MethodInvocation(
          realTarget: final target?,
          methodName: SimpleIdentifier(name: 'call'),
        )
        when _isAsyncClosure(target)) {
      rule.reportAtNode(node);
    }
  }
}

bool _isAsyncClosure(Expression function) => switch (function.unParenthesized) {
  FunctionExpression(body: FunctionBody(isAsynchronous: true)) => true,
  _ => false,
};
