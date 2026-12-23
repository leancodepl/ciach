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

/// Flags a function type that gives a name to some of its positional
/// parameters and leaves the others without one, as in
/// `void Function(int, String name)`. Named parameters always have a name,
/// so they don't count.
class AvoidPartlyNamedFunctionTypeParameters() extends AnalysisRule {
  this : super(name: code.lowerCaseName, description: code.problemMessage);

  static const code = LintCode(
    'avoid_partly_named_function_type_parameters',
    'This function type names some of its positional parameters but not others.',
    correctionMessage: 'Try naming every positional parameter or none.',
    severity: .WARNING,
  );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    registry.addGenericFunctionType(this, _Visitor(this));
  }
}

class _Visitor(final AnalysisRule rule) extends SimpleAstVisitor<void> {
  @override
  void visitGenericFunctionType(GenericFunctionType node) {
    final positional = node.parameters.parameters.where(
      (parameter) => parameter.isPositional,
    );
    if (positional.any((parameter) => parameter.name == null) &&
        positional.any((parameter) => parameter.name != null)) {
      rule.reportAtNode(node.parameters);
    }
  }
}
