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
import 'package:ciach_lints/src/loop_conditions.dart';
import 'package:ciach_lints/src/replacement_fix.dart';
import 'package:ciach_lints/src/source_text.dart';

/// Flags a loop `for (final x in xs)` whose body only returns when an element
/// matches, followed by the last `return` of its block, which a method of
/// `Iterable` says without the loop:
///
/// - `if (c) return x;` and then `return null;` is `xs.firstWhereOrNull`,
///   from `package:collection`.
/// - `if (c) return true;` and then `return false;` is `xs.any`.
/// - `if (c) return false;` and then `return true;` is `xs.every` with the
///   negated condition, written as `xs.none` from `package:collection` when
///   the condition isn't a negation.
class AvoidSearchLoops() extends AnalysisRule {
  this : super(name: code.lowerCaseName, description: code.problemMessage);

  static const code = LintCode(
    'avoid_search_loops',
    "'{0}' returns the same result without the loop.",
    correctionMessage:
        "Try replacing the loop and the 'return' after it with '{0}'.",
    severity: .WARNING,
  );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    registry.addForStatement(this, _Visitor(this, context));
  }
}

class _Visitor(final AnalysisRule rule, final RuleContext context)
    extends SimpleAstVisitor<void> {
  @override
  void visitForStatement(ForStatement node) {
    if (context.currentUnit case final unit?) {
      if (searchOf(node, unit.content) case final rewrite?) {
        rule.reportAtOffset(
          node.forKeyword.offset,
          node.rightParenthesis.end - node.forKeyword.offset,
          arguments: [rewrite.code],
        );
      }
    }
  }
}

/// Replaces the flagged loop and the `return` after it with one `return`.
class ReplaceSearchLoop({required super.context}) extends ReplacementFix {
  @override
  FixKind get fixKind => const .new(
    'ciach_lints.fix.replaceSearchLoop',
    DartFixKindPriority.standard,
    "Replace with '{0}'",
  );

  @override
  late final replacement = switch (node) {
    final ForStatement loop => searchOf(loop, unitResult.content),
    _ => null,
  };
}

/// The replacement of [loop] and the `return` after it with one `return`, or
/// `null` when [loop] isn't followed by the last `return` of its block or its
/// body does more than return when an element matches. [content] is the file's
/// text.
Replacement? searchOf(ForStatement loop, String content) {
  if ((loop.parent, loop.body)
      case (
        Block(
          statements: [
            ...,
            final ForStatement last,
            ReturnStatement(expression: final notFound?) && final end,
          ],
        ),
        Block(statements: [final IfStatement test]) || final IfStatement test,
      )
      when last == loop) {
    if (test case IfStatement(
      caseClause: null,
      elseStatement: null,
      :final expression,
      thenStatement: Block(
            statements: [ReturnStatement(expression: final found?)],
          ) ||
          ReturnStatement(expression: final found?),
    )) {
      if (LoopCondition.of(loop, expression, content) case final condition?) {
        final search = switch ((found, notFound)) {
          (SimpleIdentifier(:final element), NullLiteral())
              when element == condition.variable =>
            (
              call: condition.call('firstWhereOrNull'),
              import: collectionLibrary,
            ),
          (BooleanLiteral(value: true), BooleanLiteral(value: false))
              when condition.isNegated =>
            (call: '!${condition.callWithoutNegation('every')}', import: null),
          (BooleanLiteral(value: true), BooleanLiteral(value: false)) => (
            call: condition.call('any'),
            import: null,
          ),
          (BooleanLiteral(value: false), BooleanLiteral(value: true))
              when condition.isNegated =>
            (call: condition.callWithoutNegation('every'), import: null),
          (BooleanLiteral(value: false), BooleanLiteral(value: true)) => (
            call: condition.call('none'),
            import: collectionLibrary,
          ),
          _ => null,
        };
        if (search != null &&
            !containsComments(loop.beginToken, end.endToken)) {
          return .new(
            range: range.startEnd(loop, end),
            code: 'return ${search.call};',
            import: search.import,
          );
        }
      }
    }
  }
  return null;
}
