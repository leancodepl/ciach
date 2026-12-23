/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:analysis_server_plugin/edit/dart/correction_producer.dart';
import 'package:analysis_server_plugin/edit/dart/dart_fix_kind_priority.dart';
import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/error/error.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:analyzer_plugin/utilities/fixes/fixes.dart';
import 'package:analyzer_plugin/utilities/range_factory.dart';
import 'package:ciach_lints/src/source_text.dart';

/// Flags a logical-and pattern that makes tests before the variable pattern
/// that binds the value, as in `> 0 && final count`, and asks for the
/// variable pattern first: `final count && > 0`. The tests are relational
/// and constant patterns, which bind nothing.
///
/// A test that narrows the type that the variable gets, as `!= null` does,
/// keeps its place.
class PreferVariablePatternFirst() extends AnalysisRule {
  this : super(name: code.lowerCaseName, description: code.problemMessage);

  static const code = LintCode(
    'prefer_variable_pattern_first',
    "The pattern tests the value before the variable pattern '{0}' binds it.",
    correctionMessage: "Try replacing the pattern with '{1}'.",
    severity: .WARNING,
  );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    registry.addLogicalAndPattern(this, _Visitor(this, context));
  }
}

class _Visitor(final AnalysisRule rule, final RuleContext context)
    extends SimpleAstVisitor<void> {
  @override
  void visitLogicalAndPattern(LogicalAndPattern node) {
    if (context.currentUnit case final unit?) {
      if (VariableFirstRewrite.of(node, unit.content) case final rewrite?) {
        rule.reportAtNode(
          rewrite.replaced,
          arguments: [rewrite.variable.toSource(), rewrite.replacement],
        );
      }
    }
  }
}

/// Moves the variable pattern of the flagged pattern before its tests.
class MoveVariablePatternFirst({required super.context})
    extends ResolvedCorrectionProducer {
  static const kind = FixKind(
    'ciach_lints.fix.moveVariablePatternFirst',
    DartFixKindPriority.standard,
    "Replace with '{0}'",
  );

  late final _rewrite = switch (node) {
    final LogicalAndPattern pattern ||
    NullCheckPattern(
      pattern: ParenthesizedPattern(:final LogicalAndPattern pattern),
    ) => VariableFirstRewrite.of(pattern, unitResult.content),
    _ => null,
  };

  @override
  CorrectionApplicability get applicability => .automatically;

  @override
  FixKind get fixKind => kind;

  @override
  List<String> get fixArguments => [?_rewrite?.replacement];

  @override
  Future<void> compute(ChangeBuilder builder) async {
    if (_rewrite case final rewrite?) {
      await builder.addDartFileEdit(
        file,
        (builder) => builder.addSimpleReplacement(
          range.node(rewrite.replaced),
          rewrite.replacement,
        ),
      );
    }
  }
}

/// The rewrite of a logical-and pattern whose [tests] come before its
/// [variable] pattern. When the logical-and pattern is the operand of a
/// null-check pattern, as in `(> 0 && final count)?`, the null check moves
/// onto the variable, `final count? && > 0`, and [replaced] is the
/// null-check pattern.
final class VariableFirstRewrite._({
  required final DartPattern replaced,
  required final DeclaredVariablePattern variable,
  required final DartPattern tests,
  required final String content,
}) {
  /// The rewrite of [pattern] in [content], the file's text, or `null` when
  /// its right operand isn't a variable pattern, its left operand makes
  /// other patterns than tests, or the tests narrow the type that the
  /// variable gets.
  static VariableFirstRewrite? of(LogicalAndPattern pattern, String content) =>
      switch (pattern) {
        // The variable gets the type of the value that the tests match, or a
        // type that every such value has, so that it keeps its type, and the
        // tests keep the type that they match, when they move after it.
        LogicalAndPattern(
          leftOperand: final tests,
          rightOperand: DeclaredVariablePattern(
                declaredFragment: BindPatternVariableFragment(:final element),
              ) &&
              final variable,
          :final matchedValueType?,
        )
            when _isTest(tests) &&
                element.library!.typeSystem.isSubtypeOf(
                  matchedValueType,
                  element.type,
                ) =>
          ._(
            replaced: _nullCheckAround(pattern) ?? pattern,
            variable: variable,
            tests: tests,
            content: content,
          ),
        _ => null,
      };

  /// The source that replaces [replaced].
  String get replacement {
    final nullCheck = replaced is NullCheckPattern ? '?' : '';
    return '${sourceOf(variable, content)}$nullCheck && ${sourceOf(tests, content)}';
  }
}

/// Whether [pattern] only tests the value: a relational or constant
/// pattern, or a logical-and pattern of them.
bool _isTest(DartPattern pattern) => switch (pattern) {
  RelationalPattern() || ConstantPattern() => true,
  LogicalAndPattern(:final leftOperand, :final rightOperand) =>
    _isTest(leftOperand) && _isTest(rightOperand),
  _ => false,
};

/// The null-check pattern whose operand is [pattern] in parentheses, or
/// `null` when there is none.
NullCheckPattern? _nullCheckAround(LogicalAndPattern pattern) =>
    switch (pattern.parent) {
      ParenthesizedPattern(parent: final NullCheckPattern nullCheck) =>
        nullCheck,
      _ => null,
    };
