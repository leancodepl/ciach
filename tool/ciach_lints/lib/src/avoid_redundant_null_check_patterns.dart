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
import 'package:ciach_lints/src/library_of.dart';
import 'package:ciach_lints/src/replacement_fix.dart';
import 'package:ciach_lints/src/source_text.dart';

/// Flags a null-check pattern around a pattern that never matches `null`: a
/// record, list or map pattern, or an object pattern of a non-nullable type,
/// as in `case (:final range, :final code)?`. The lint asks for the pattern
/// without the `?`, which matches the same values and gives its variables
/// the same types.
///
/// A null-check pattern on a value whose type isn't nullable is left to the
/// analyzer's `unnecessary_null_check_pattern` warning.
class AvoidRedundantNullCheckPatterns() extends AnalysisRule {
  this : super(name: code.lowerCaseName, description: code.problemMessage);

  static const code = LintCode(
    'avoid_redundant_null_check_patterns',
    "The null-check pattern has no effect because {0} never matches 'null'.",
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
    registry.addNullCheckPattern(this, _Visitor(this, context));
  }
}

class _Visitor(final AnalysisRule rule, final RuleContext context)
    extends SimpleAstVisitor<void> {
  @override
  void visitNullCheckPattern(NullCheckPattern node) {
    if (context.currentUnit case final unit?) {
      if (RedundantNullCheck.of(node, unit.content) case final redundant?) {
        rule.reportAtNode(
          node,
          arguments: [redundant.kind, redundant.replacement.code],
        );
      }
    }
  }
}

/// Replaces the flagged null-check pattern with its operand.
class RemoveNullCheckPattern({required super.context}) extends ReplacementFix {
  @override
  FixKind get fixKind => const .new(
    'ciach_lints.fix.removeNullCheckPattern',
    DartFixKindPriority.standard,
    "Replace with '{0}'",
  );

  @override
  late final replacement = switch (node) {
    final NullCheckPattern pattern => RedundantNullCheck.of(
      pattern,
      unitResult.content,
    )?.replacement,
    _ => null,
  };
}

/// The [replacement] of a null-check pattern with its operand, which never
/// matches `null`. The [kind] of the operand is for the message, such as "a
/// record pattern".
final class RedundantNullCheck._(
  final Replacement replacement,
  final String kind,
) {
  /// The redundant null check of [pattern], or `null` when its operand can
  /// match `null` or the value that it matches can't be `null`. [content] is
  /// the file's text.
  static RedundantNullCheck? of(NullCheckPattern pattern, String content) {
    final typeSystem = libraryOf(pattern).typeSystem;
    final operand = _unparenthesized(pattern.pattern);
    final kind = switch ((pattern.matchedValueType, operand)) {
      (null, _) => null,
      (final matched?, _) when typeSystem.isNonNullable(matched) => null,
      (_, RecordPattern()) => 'a record pattern',
      (_, ListPattern()) => 'a list pattern',
      (_, MapPattern()) => 'a map pattern',
      (_, ObjectPattern(type: NamedType(:final type?)))
          when typeSystem.isNonNullable(type) =>
        'an object pattern of a non-nullable type',
      _ => null,
    };
    if (kind == null) {
      return null;
    }
    return ._(
      .new(range: range.node(pattern), code: sourceOf(operand, content)),
      kind,
    );
  }
}

/// [pattern] without the parentheses around it.
DartPattern _unparenthesized(DartPattern pattern) => switch (pattern) {
  ParenthesizedPattern(:final pattern) => _unparenthesized(pattern),
  _ => pattern,
};
