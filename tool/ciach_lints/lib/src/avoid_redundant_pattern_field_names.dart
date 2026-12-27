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
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart';
import 'package:analyzer_plugin/utilities/fixes/fixes.dart';
import 'package:analyzer_plugin/utilities/range_factory.dart';
import 'package:ciach_lints/src/replacement_fix.dart';

/// Flags the name of a field of an object or record pattern when the
/// field's variable has the same name, as in `Token(text: final text?)`. The
/// lint asks for the field name to be left out, as in `Token(:final text?)`,
/// which Dart allows when the field's pattern is a variable pattern, alone or
/// inside cast, null-check and null-assert patterns.
///
/// A field whose pattern only declares the variable, in parentheses or not,
/// as in `Point(x: final x)`, is left to the `simplify_variable_pattern`
/// lint.
class AvoidRedundantPatternFieldNames() extends AnalysisRule {
  this : super(name: code.lowerCaseName, description: code.problemMessage);

  static const code = LintCode(
    'avoid_redundant_pattern_field_names',
    "The field name '{0}' repeats the name of the field's variable.",
    correctionMessage: "Try replacing the field with '{1}'.",
    severity: .WARNING,
  );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    registry.addPatternField(this, _Visitor(this));
  }
}

class _Visitor(final AnalysisRule rule) extends SimpleAstVisitor<void> {
  @override
  void visitPatternField(PatternField node) {
    if (RedundantFieldName.of(node) case final redundant?) {
      rule.reportAtNode(
        redundant.name,
        arguments: [redundant.name.name!.lexeme, redundant.replacement.preview],
      );
    }
  }
}

/// Leaves out the flagged field name.
class RemovePatternFieldName({required super.context}) extends ReplacementFix {
  @override
  FixKind get fixKind => const .new(
    'ciach_lints.fix.removePatternFieldName',
    DartFixKindPriority.standard,
    "Replace with '{0}'",
  );

  @override
  late final replacement = switch (node.parent) {
    final PatternField field => RedundantFieldName.of(field)?.replacement,
    _ => null,
  };
}

/// A [field] whose [name] repeats the name of its variable.
final class RedundantFieldName._(
  final PatternField field,
  final PatternFieldName name,
) {
  /// The redundant name of [field], or `null` when [field] has no name, its
  /// name differs from the name of its variable, or its pattern only
  /// declares the variable, in parentheses or not.
  static RedundantFieldName? of(PatternField field) =>
      switch ((field.name, field.pattern)) {
        // `simplify_variable_pattern` flags these.
        _ when field.pattern.unParenthesized is DeclaredVariablePattern => null,
        (PatternFieldName(:final name?) && final fieldName, final pattern)
            when name.lexeme == _variableOf(pattern)?.name.lexeme =>
          ._(field, fieldName),
        _ => null,
      };

  /// The replacement of [field] with `:final x?` for `x: final x?`. A comment
  /// between the colon and the pattern stays, with the space around it.
  Replacement get replacement {
    final pattern = field.pattern;
    return .new(
      range: pattern.beginToken.precedingComments == null
          ? range.startStart(name, pattern)
          : range.startEnd(name, name.colon),
      code: ':',
      preview: ':${pattern.toSource()}',
    );
  }
}

/// The variable pattern of [pattern] when it is one or is inside cast,
/// null-check and null-assert patterns, which a field without a name allows.
VariablePattern? _variableOf(DartPattern pattern) => switch (pattern) {
  VariablePattern() => pattern,
  CastPattern(:final pattern) ||
  NullCheckPattern(:final pattern) ||
  NullAssertPattern(:final pattern) ||
  ParenthesizedPattern(:final pattern) => _variableOf(pattern),
  _ => null,
};
