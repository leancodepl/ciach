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
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/error/error.dart';
import 'package:analyzer_plugin/utilities/fixes/fixes.dart';
import 'package:analyzer_plugin/utilities/range_factory.dart';
import 'package:ciach_lints/src/constants.dart';
import 'package:ciach_lints/src/library_of.dart';
import 'package:ciach_lints/src/name_chains.dart';
import 'package:ciach_lints/src/replacement_fix.dart';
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
      if (ifNullAssignmentOf(node, unit.content) case final assignment?) {
        rule.reportAtNode(node, arguments: [assignment.code]);
      }
    }
  }
}

/// Replaces the flagged `if` statement with the `??=` assignment.
class ReplaceWithIfNullAssignment({required super.context})
    extends ReplacementFix {
  @override
  FixKind get fixKind => const .new(
    'ciach_lints.fix.replaceWithIfNullAssignment',
    DartFixKindPriority.standard,
    "Replace with '{0}'",
  );

  @override
  late final replacement = switch (node) {
    final IfStatement statement => ifNullAssignmentOf(
      statement,
      unitResult.content,
    ),
    _ => null,
  };
}

/// The replacement of [statement] with a `??=` statement, or `null` when
/// [statement] does more than assign to a missing key, when reading the map or
/// the key twice may give another value, or when the map's values can be
/// `null`. [content] is the file's text.
Replacement? ifNullAssignmentOf(IfStatement statement, String content) {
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
      final LibraryElement(:typeSystem, :typeProvider) = libraryOf(statement);
      final valueType = mapType
          .asInstanceOf(typeProvider.mapElement)
          ?.typeArguments
          .last;
      if (valueType != null &&
          typeSystem.isNonNullable(valueType) &&
          (map is ThisExpression || isNameChain(map)) &&
          (hasConstantValue(key) || isNameChain(key)) &&
          sourceOf(assignedMap, content) == mapCode &&
          sourceOf(assignedKey, content) == keyCode &&
          !containsComments(statement.beginToken, statement.endToken)) {
        return .new(
          range: range.node(statement),
          code: '$mapCode[$keyCode] ??= ${sourceOf(rightHandSide, content)};',
        );
      }
    }
  }
  return null;
}
