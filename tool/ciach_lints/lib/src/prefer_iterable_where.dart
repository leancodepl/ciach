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
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/error/error.dart';
import 'package:analyzer_plugin/utilities/fixes/fixes.dart';
import 'package:analyzer_plugin/utilities/range_factory.dart';
import 'package:ciach_lints/src/guard_tests.dart';
import 'package:ciach_lints/src/loop_conditions.dart';
import 'package:ciach_lints/src/replacement_fix.dart';
import 'package:ciach_lints/src/source_text.dart';

/// Flags a list or set literal whose one element is
/// `for (final x in xs) if (c) x`, which `xs.where((x) => c).toList()` or
/// `.toSet()` says without a loop. A negated condition `!c` becomes
/// `whereNot` from `package:collection`, `x is T` becomes `whereType<T>()`,
/// and `x != null` becomes `nonNulls`.
class PreferIterableWhere() extends AnalysisRule {
  this : super(name: code.lowerCaseName, description: code.problemMessage);

  static const code = LintCode(
    'prefer_iterable_where',
    "'{0}' builds the same collection.",
    correctionMessage: "Try replacing the literal with '{0}'.",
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
      ..addListLiteral(this, visitor)
      ..addSetOrMapLiteral(this, visitor);
  }
}

class _Visitor(final AnalysisRule rule, final RuleContext context)
    extends SimpleAstVisitor<void> {
  @override
  void visitListLiteral(ListLiteral node) => _check(node);

  @override
  void visitSetOrMapLiteral(SetOrMapLiteral node) => _check(node);

  void _check(TypedLiteral node) {
    if (context.currentUnit case final unit?) {
      if (filterOf(node, unit.content) case final rewrite?) {
        rule.reportAtNode(node, arguments: [rewrite.code]);
      }
    }
  }
}

/// Replaces the flagged literal with the code that filters the iterable, such
/// as a call of `where`.
class ReplaceWithWhere({required super.context}) extends ReplacementFix {
  @override
  FixKind get fixKind => const .new(
    'ciach_lints.fix.replaceWithWhere',
    DartFixKindPriority.standard,
    "Replace with '{0}'",
  );

  @override
  late final replacement = switch (node) {
    final TypedLiteral literal => filterOf(literal, unitResult.content),
    _ => null,
  };
}

/// The replacement of [literal] with a call that filters an iterable, or
/// `null` when [literal] does more than filter the elements of an `Iterable`.
/// [content] is the file's text.
Replacement? filterOf(TypedLiteral literal, String content) {
  final elements = switch (literal) {
    ListLiteral(:final elements) ||
    SetOrMapLiteral(:final elements) => elements,
  };
  if ((elements, literal.staticType)
      case (
        [
          ForElement(
                body: IfElement(
                  caseClause: null,
                  elseElement: null,
                  :final expression,
                  thenElement: SimpleIdentifier(element: final yielded),
                ),
              ) &&
              final loop,
        ],
        InterfaceType(typeArguments: [final elementType]),
      )
      when !containsComments(literal.beginToken, literal.endToken)) {
    if (LoopCondition.of(loop, expression, content) case final condition?
        when yielded == condition.variable) {
      final filter = _filterOf(
        condition,
        guardTestOf(expression),
        elementType,
        content,
      );
      if (filter != null) {
        return .new(
          range: range.node(literal),
          code: '$filter.${literal is ListLiteral ? 'toList' : 'toSet'}()',
          import: condition.isNegated ? collectionLibrary : null,
        );
      }
    }
  }
  return null;
}

/// Returns the code that filters the iterable of a loop by [condition], such
/// as `xs.where((x) => x > 0)`, or `null` when its elements wouldn't have the
/// type [elementType], which the elements of the flagged literal have. [test]
/// is the test that [condition] makes on one variable, if it makes one.
String? _filterOf(
  LoopCondition condition,
  GuardTest? test,
  DartType elementType,
  String content,
) {
  final LoopCondition(:variable, :iterable) = condition;
  final typeSystem = variable.library!.typeSystem;
  return switch (test) {
    TypeTest(variable: SimpleIdentifier(:final element), :final type)
        when element == variable =>
      // When `whereType` would give another element type, `where` isn't
      // suggested either, as `prefer_iterable_whereType` flags it.
      type.type == elementType
          ? '$iterable.whereType<${sourceOf(type, content)}>()'
          : null,
    NullTest(variable: SimpleIdentifier(:final element))
        when element == variable &&
            typeSystem.isNonNullable(elementType) &&
            elementType == typeSystem.promoteToNonNull(variable.type) =>
      '$iterable.nonNulls',
    // A literal whose context widens its element type, as in
    // `List<num> l = [for (final x in ints) if (x > 0) x]`, builds a
    // `List<num>`, which `ints.where(…).toList()` doesn't.
    _ when elementType != variable.type => null,
    _ when condition.isNegated => condition.callWithoutNegation('whereNot'),
    _ => condition.call('where'),
  };
}
