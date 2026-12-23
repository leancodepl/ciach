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
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/dart/element/type_provider.dart';
import 'package:analyzer/dart/element/type_system.dart';
import 'package:analyzer/error/error.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:analyzer_plugin/utilities/fixes/fixes.dart';
import 'package:analyzer_plugin/utilities/range_factory.dart';
import 'package:ciach_lints/src/guard_tests.dart';
import 'package:ciach_lints/src/loop_conditions.dart';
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
      if (WhereRewrite.of(
            node,
            context.typeSystem,
            context.typeProvider,
            unit.content,
          )
          case final rewrite?) {
        rule.reportAtNode(node, arguments: [rewrite.code]);
      }
    }
  }
}

/// Replaces the flagged literal with the code that filters the iterable, such
/// as a call of `where`.
class ReplaceWithWhere({required super.context})
    extends ResolvedCorrectionProducer {
  static const kind = FixKind(
    'ciach_lints.fix.replaceWithWhere',
    DartFixKindPriority.standard,
    "Replace with '{0}'",
  );

  static final _collection = Uri.parse('package:collection/collection.dart');

  late final _rewrite = switch (node) {
    final TypedLiteral literal => WhereRewrite.of(
      literal,
      typeSystem,
      typeProvider,
      unitResult.content,
    ),
    _ => null,
  };

  @override
  CorrectionApplicability get applicability => .automatically;

  @override
  FixKind get fixKind => kind;

  @override
  List<String> get fixArguments => [?_rewrite?.code];

  @override
  Future<void> compute(ChangeBuilder builder) async {
    if (_rewrite case final rewrite?) {
      await builder.addDartFileEdit(file, (builder) {
        if (rewrite.needsCollection) {
          builder.importLibrary(_collection);
        }
        builder.addSimpleReplacement(range.node(node), rewrite.code);
      });
    }
  }
}

/// The [code] that builds what a flagged literal builds, and whether it
/// [needsCollection] for `whereNot`.
class WhereRewrite._({
  required final String code,
  required final bool needsCollection,
}) {
  /// The rewrite of [literal], or `null` when [literal] does more than filter
  /// the elements of an `Iterable`. [content] is the file's text.
  static WhereRewrite? of(
    TypedLiteral literal,
    TypeSystem typeSystem,
    TypeProvider typeProvider,
    String content,
  ) {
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
      if (LoopCondition.of(loop, expression, typeSystem, typeProvider, content)
          case final condition? when yielded == condition.variable) {
        final filter = _filterOf(
          condition,
          guardTestOf(expression),
          elementType,
          typeSystem,
          content,
        );
        if (filter != null) {
          return ._(
            code: '$filter.${literal is ListLiteral ? 'toList' : 'toSet'}()',
            needsCollection: condition.isNegated,
          );
        }
      }
    }
    return null;
  }
}

/// Returns the code that filters the iterable of a loop by [condition], such
/// as `xs.where((x) => x > 0)`, or `null` when its elements wouldn't have the
/// type [elementType], which the elements of the flagged literal have. [test]
/// is the test that [condition] makes on one variable, if it makes one.
String? _filterOf(
  LoopCondition condition,
  GuardTest? test,
  DartType elementType,
  TypeSystem typeSystem,
  String content,
) {
  final LoopCondition(:variable, :iterable) = condition;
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
