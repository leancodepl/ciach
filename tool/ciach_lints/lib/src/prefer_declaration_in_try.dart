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
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/error/error.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:analyzer_plugin/utilities/fixes/fixes.dart';
import 'package:analyzer_plugin/utilities/range_factory.dart';

/// Flags a local variable that is declared without a value, or with `null`,
/// before a `try` statement, when the `try` block assigns it once, in a
/// statement of its own, and reads it only after that statement. Only other
/// declarations may stand between the variable and the `try`, and the variable
/// must be the only one that its declaration declares.
class PreferDeclarationInTry() extends AnalysisRule {
  this : super(name: code.lowerCaseName, description: code.problemMessage);

  static const code = LintCode(
    'prefer_declaration_in_try',
    "The declaration of '{0}' can move into the 'try' block as '{1}'.",
    correctionMessage: "Try declaring '{0}' where the 'try' block assigns it.",
    severity: .WARNING,
  );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    registry.addVariableDeclarationStatement(this, _Visitor(this));
  }
}

class _Visitor(final AnalysisRule rule) extends SimpleAstVisitor<void> {
  @override
  void visitVariableDeclarationStatement(VariableDeclarationStatement node) {
    if (node.variables.variables case [final variable]) {
      if (DeclarationMove.of(variable) case final move?) {
        rule.reportAtToken(
          variable.name,
          arguments: [variable.name.lexeme, move.replacement],
        );
      }
    }
  }
}

/// Deletes the flagged declaration and declares the variable at its
/// assignment in the `try` block, with the declared type, if any.
class MoveDeclarationIntoTry({required super.context})
    extends ResolvedCorrectionProducer {
  static const kind = FixKind(
    'ciach_lints.fix.moveDeclarationIntoTry',
    DartFixKindPriority.standard,
    "Move the declaration into the 'try' block as '{0}'",
  );

  late final _move = switch (node) {
    final VariableDeclaration variable => DeclarationMove.of(variable),
    _ => null,
  };

  @override
  CorrectionApplicability get applicability => .automatically;

  @override
  FixKind get fixKind => kind;

  @override
  List<String> get fixArguments => [?_move?.replacement];

  @override
  Future<void> compute(ChangeBuilder builder) async {
    if (_move case final move? when move.canBeFixed) {
      await builder.addDartFileEdit(file, (builder) {
        builder
          ..addDeletion(
            range.endEnd(move.statement.beginToken.previous!, move.statement),
          )
          ..addSimpleInsertion(move.assignment.offset, '${move.keywords} ');
      });
    }
  }
}

/// A [variable], declared alone by [statement], that can be declared at its
/// only [assignment] instead, a statement `x = …;` in the block of a `try`.
class DeclarationMove._(
  final VariableDeclarationStatement statement,
  final VariableDeclaration variable,
  final ExpressionStatement assignment,
) {
  /// `final` and the declared type, if any, such as `final int`.
  String get keywords => switch (statement.variables.type) {
    null => 'final',
    final type => 'final ${type.toSource()}',
  };

  /// The declaration that replaces the assignment, such as `final x = …`.
  String get replacement => '$keywords ${variable.name.lexeme} = …';

  /// Whether the fix can move the declaration without losing a comment or an
  /// annotation, or changing the type of the variable. A variable declared
  /// without a type has the type `dynamic`, which `final x = …` keeps only
  /// when the assigned value has that type too.
  bool get canBeFixed {
    if (statement.variables.metadata.isNotEmpty || _hasComments(statement)) {
      return false;
    }
    return statement.variables.type != null ||
        (assignment.expression as AssignmentExpression).rightHandSide.staticType
            is DynamicType;
  }

  /// The move of [variable], or `null` when [variable] isn't declared alone,
  /// without a value, before a `try` that uses it as [PreferDeclarationInTry]
  /// describes.
  static DeclarationMove? of(VariableDeclaration variable) {
    if (variable case VariableDeclaration(
      parent: VariableDeclarationList(
        isConst: false,
        variables: [_],
        parent: final VariableDeclarationStatement statement,
      ),
      initializer: null || NullLiteral(),
      declaredFragment: VariableFragment(:final element),
    )) {
      final statements = switch (statement.parent) {
        Block(:final statements) ||
        SwitchMember(:final statements) => statements,
        _ => const <Statement>[],
      };
      final later = statements.skip(statements.indexOf(statement) + 1);
      final tryStatement = later
          .skipWhile((next) => next is VariableDeclarationStatement)
          .firstOrNull;
      if (tryStatement is! TryStatement) {
        return null;
      }
      final uses = _Uses(element);
      for (final statement in later) {
        statement.accept(uses);
      }
      if (uses.writes
          case [
            AssignmentExpression(
              operator: Token(type: .EQ),
              leftHandSide: SimpleIdentifier(),
              parent: final ExpressionStatement assignment,
            ),
          ]
          when assignment.parent == tryStatement.body) {
        final readsInTry = uses.reads.every(
          (read) =>
              read.offset >= assignment.end &&
              read.end <= tryStatement.body.end,
        );
        return readsInTry ? ._(statement, variable, assignment) : null;
      }
    }
    return null;
  }
}

/// Whether a comment precedes any token of [statement].
bool _hasComments(AstNode statement) {
  for (
    Token? token = statement.beginToken;
    token != null && token != statement.endToken.next;
    token = token.next
  ) {
    if (token.precedingComments != null) {
      return true;
    }
  }
  return false;
}

/// The [writes] of a local variable's [element], each an assignment, an
/// increment or a pattern that assigns it, and its other [reads].
final class _Uses(final Element element) extends RecursiveAstVisitor<void> {
  final writes = <AstNode>[];
  final reads = <SimpleIdentifier>[];

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    _addWrite(node);
    super.visitAssignmentExpression(node);
  }

  @override
  void visitPrefixExpression(PrefixExpression node) {
    _addWrite(node);
    super.visitPrefixExpression(node);
  }

  @override
  void visitPostfixExpression(PostfixExpression node) {
    _addWrite(node);
    super.visitPostfixExpression(node);
  }

  @override
  void visitAssignedVariablePattern(AssignedVariablePattern node) {
    if (node.element == element) {
      writes.add(node);
    }
  }

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (node.element == element) {
      if (node.inSetterContext()) {
        // A write that no compound assignment holds, such as the variable of
        // `for (x in xs)`.
        if (node.parent is! CompoundAssignmentExpression) {
          writes.add(node);
        }
      } else {
        reads.add(node);
      }
    }
  }

  void _addWrite(CompoundAssignmentExpression node) {
    if (node.writeElement == element) {
      writes.add(node);
    }
  }
}
