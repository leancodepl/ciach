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
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/error/error.dart';

/// Flags a read of a group of a `Match` from `dart:core` by a number other
/// than 0: `match[1]`, `match.group(1)` and `match.groups([1, 2])`. Group 0
/// is the whole match, which has no name.
class PreferNamedRegexGroups() extends AnalysisRule {
  this : super(name: code.lowerCaseName, description: code.problemMessage);

  static const code = LintCode(
    'prefer_named_regex_groups',
    'The group of the match is read by its number.',
    correctionMessage: "Try naming the group with '(?<name>...)' and reading it with 'namedGroup'.",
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
      ..addIndexExpression(this, visitor)
      ..addMethodInvocation(this, visitor);
  }
}

class _Visitor(final AnalysisRule rule) extends SimpleAstVisitor<void> {
  @override
  void visitIndexExpression(IndexExpression node) {
    if (_isMatch(node.realTarget.staticType) && _isGroupNumber(node.index)) {
      rule.reportAtNode(node);
    }
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node
        case MethodInvocation(
          realTarget: final target?,
          argumentList: ArgumentList(arguments: [final argument]),
        )
        when _isMatch(target.staticType) &&
            switch ((node.methodName.name, argument)) {
              ('group', _) => _isGroupNumber(argument),
              ('groups', ListLiteral(:final elements)) => elements.any(
                _isGroupNumber,
              ),
              _ => false,
            }) {
      rule.reportAtNode(node);
    }
  }
}

/// Whether [type] is `Match` from `dart:core` or one of its subtypes, such as
/// `RegExpMatch`.
bool _isMatch(DartType? type) =>
    type is InterfaceType &&
    [type, ...type.allSupertypes].any(
      (supertype) =>
          supertype.element.name == 'Match' &&
          supertype.element.library.isDartCore,
    );

/// Whether [group] is an integer literal other than 0.
bool _isGroupNumber(AstNode group) => switch (group) {
  IntegerLiteral(:final value) => value != 0,
  _ => false,
};
