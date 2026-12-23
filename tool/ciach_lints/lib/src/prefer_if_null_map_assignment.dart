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
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/dart/element/type_provider.dart';
import 'package:analyzer/dart/element/type_system.dart';
import 'package:analyzer/error/error.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:analyzer_plugin/utilities/fixes/fixes.dart';
import 'package:analyzer_plugin/utilities/range_factory.dart';
import 'package:ciach_lints/src/name_chains.dart';
import 'package:ciach_lints/src/source_text.dart';

/// Flags `if (!map.containsKey(key)) map[key] = value;`, which
/// `map[key] ??= value;` says when the map's values can't be `null`: then
/// `map[key]` is `null` exactly when the key is missing. Both forms evaluate
/// `value` only when the key is missing.
class PreferIfNullMapAssignment() extends AnalysisRule {
  this : super(name: code.lowerCaseName, description: code.problemMessage);

  static const code = LintCode(
    'prefer_if_null_map_assignment',
    "'{0}' assigns the value only when the key is missing.",
    correctionMessage: "Try replacing the 'if' statement with '{0}'.",
    severity: .WARNING,
  );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    registry.addIfStatement(this, _Visitor(this, context));
  }
}

class _Visitor(final AnalysisRule rule, final RuleContext context)
    extends SimpleAstVisitor<void> {
  @override
  void visitIfStatement(IfStatement node) {
    if (context.currentUnit case final unit?) {
      if (MapAssignmentRewrite.of(
            node,
            context.typeSystem,
            context.typeProvider,
            unit.content,
          )
          case final assignment?) {
        rule.reportAtNode(node, arguments: [assignment.code]);
      }
    }
  }
}

/// Replaces the flagged `if` statement with the `??=` assignment.
class ReplaceWithIfNullAssignment({required super.context})
    extends ResolvedCorrectionProducer {
  static const kind = FixKind(
    'ciach_lints.fix.replaceWithIfNullAssignment',
    DartFixKindPriority.standard,
    "Replace with '{0}'",
  );

  late final _assignment = switch (node) {
    final IfStatement statement => MapAssignmentRewrite.of(
      statement,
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
  List<String> get fixArguments => [?_assignment?.code];

  @override
  Future<void> compute(ChangeBuilder builder) async {
    if (_assignment case final assignment?) {
      await builder.addDartFileEdit(file, (builder) {
        builder.addSimpleReplacement(range.node(node), assignment.code);
      });
    }
  }
}

/// The [code] of the `??=` statement that replaces a flagged `if` statement.
class MapAssignmentRewrite._(final String code) {
  /// The assignment that [statement] makes, or `null` when [statement] does
  /// more than assign to a missing key, when reading the map or the key
  /// twice may give another value, or when the map's values can be `null`.
  /// [content] is the file's text.
  static MapAssignmentRewrite? of(
    IfStatement statement,
    TypeSystem typeSystem,
    TypeProvider typeProvider,
    String content,
  ) {
    if (statement case IfStatement(
      caseClause: null,
      elseStatement: null,
      expression: PrefixExpression(
        operator: Token(type: .BANG),
        operand: MethodInvocation(
          target: final map? &&
              Expression(staticType: final InterfaceType mapType),
          operator: Token(type: .PERIOD),
          methodName: SimpleIdentifier(name: 'containsKey'),
          argumentList: ArgumentList(arguments: [final Expression key]),
        ),
      ),
      :final thenStatement,
    )) {
      if (switch (thenStatement) {
            Block(statements: [final only]) => only,
            _ => thenStatement,
          }
          case ExpressionStatement(
            expression: AssignmentExpression(
              operator: Token(type: .EQ),
              leftHandSide: IndexExpression(
                target: final assignedMap?,
                index: final assignedKey,
                question: null,
                period: null,
              ),
              :final rightHandSide,
            ),
          )) {
        final mapCode = sourceOf(map, content);
        final keyCode = sourceOf(key, content);
        final valueType = mapType
            .asInstanceOf(typeProvider.mapElement)
            ?.typeArguments
            .last;
        if (valueType != null &&
            typeSystem.isNonNullable(valueType) &&
            (map is ThisExpression || isNameChain(map)) &&
            (_isConstant(key) || isNameChain(key)) &&
            sourceOf(assignedMap, content) == mapCode &&
            sourceOf(assignedKey, content) == keyCode &&
            !containsComments(statement.beginToken, statement.endToken)) {
          return ._(
            '$mapCode[$keyCode] ??= ${sourceOf(rightHandSide, content)};',
          );
        }
      }
    }
    return null;
  }
}

/// Whether [key] is a constant expression, which evaluates to the same
/// value each time.
bool _isConstant(Expression key) => key.computeConstantValue()?.value != null;
