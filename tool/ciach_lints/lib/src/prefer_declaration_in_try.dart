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
import 'package:analyzer/dart/element/type_system.dart';
import 'package:analyzer/error/error.dart';
import 'package:analyzer/source/source_range.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:analyzer_plugin/utilities/fixes/fixes.dart';
import 'package:analyzer_plugin/utilities/range_factory.dart';
import 'package:ciach_lints/src/constants.dart';
import 'package:collection/collection.dart';

/// Flags a local variable that is declared without a value, or with a
/// constant such as `0` or `null`, when all its uses are in the `try` block
/// of a `try` statement later in the same block.
///
/// When the first use is a statement `x = …;` in the `try` block, and no
/// other use is part of it, the variable is declared there: as `final x = …`
/// when nothing else writes it, and as `var x = …` otherwise. The constant is
/// dropped then, because nothing reads it. Any other declaration moves
/// unchanged to the statement of the `try` block that holds
/// the first use. A declaration of several variables is flagged only when all
/// of them can move into the same `try` block.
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
    for (final variable in node.variables.variables) {
      if (DeclarationMove.of(variable) case final move?) {
        rule.reportAtToken(
          variable.name,
          arguments: [variable.name.lexeme, move.replacement],
        );
      }
    }
  }
}

/// Deletes the flagged declaration and declares the variable at its first
/// assignment in the `try` block, with the declared type only when the
/// variable needs it, or moves the declaration unchanged to the statement of
/// the `try` block that holds the first use.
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
        builder.addDeletion(
          range.endEnd(move.statement.beginToken.previous!, move.statement),
        );
        if (move.assignment case final assignment?) {
          builder.addSimpleInsertion(assignment.offset, '${move.keywords} ');
          if (move.typeNameEdit case (:final range, :final text)) {
            builder.addSimpleReplacement(range, text);
          }
        } else {
          final offset = move.firstUse.offset;
          final text = utils.getNodeText(move.statement);
          final indent = utils.getLinePrefix(offset);
          builder.addSimpleInsertion(offset, '$text${utils.endOfLine}$indent');
        }
      });
    }
  }
}

/// The move of a [variable] that [statement] declares into the block of a
/// `try`, before [firstUse], the statement of that block that holds the first
/// use of the variables of [statement].
///
/// When [assignment] isn't `null`, it is [firstUse], a statement `x = …;`
/// that can declare [variable] instead. Otherwise [statement] moves
/// unchanged.
class DeclarationMove._(
  final VariableDeclarationStatement statement,
  final VariableDeclaration variable,
  final Statement firstUse,
  final ExpressionStatement? assignment, {
  required final bool isOnlyWrite,
}) {
  /// `final` when [assignment] is the only write of the variable, and `var`
  /// otherwise, or the declared type instead of `var` and after `final` when
  /// the variable would get another type without it, such as `final double`
  /// for `d = 1`. The type after `final` has no `?` when [_isNeverNull].
  String get keywords => switch (statement.variables.type) {
    final type? when !_typeIsInferred(type) =>
      isOnlyWrite ? 'final ${_sourceOf(type)}' : type.toSource(),
    _ => isOnlyWrite ? 'final' : 'var',
  };

  /// The source of [type], without its `?` when [_isNeverNull].
  String _sourceOf(TypeAnnotation type) {
    final source = type.toSource();
    return _isNeverNull && type.question != null
        ? source.substring(0, source.length - 1)
        : source;
  }

  /// Whether nothing but [assignment] writes the variable, and its value can't
  /// be `null`. Dart then treats the variable of `int? x; x = 1;` as an `int`
  /// after the assignment, but not the one of `final int? x = 1;`.
  late final bool _isNeverNull =
      isOnlyWrite && _typeSystem.isNonNullable(_value.staticType!);

  TypeSystem get _typeSystem =>
      variable.declaredFragment!.element.library!.typeSystem;

  Expression get _value =>
      (assignment!.expression as AssignmentExpression).rightHandSide;

  /// Whether `final x = …` gives the variable the [type] that it was declared
  /// with, or the non-nullable form of [type] when [_isNeverNull]. The
  /// assigned value must have that type and must not take it from
  /// the declaration, as `[1]` takes `List<num>` from `final List<num> xs`,
  /// unless it is a dot shorthand that [_typeNameIn] can name the type in.
  bool _typeIsInferred(TypeAnnotation type) =>
      _value.staticType == _typeAfterAssignment(type) &&
      (_hasOwnType(_value) || (type is NamedType && _typeNameIn(type) != null));

  /// The type that the variable, declared with [type], has after [assignment].
  DartType _typeAfterAssignment(TypeAnnotation type) =>
      _isNeverNull ? _typeSystem.promoteToNonNull(type.type!) : type.type!;

  /// The edit that names the declared type in the dot shorthand that the
  /// variable is assigned, such as `int` in `int.parse(text)`, when the type
  /// moves out of the declaration.
  ({SourceRange range, String text})? get typeNameEdit =>
      switch (statement.variables.type) {
        final NamedType type when _typeIsInferred(type) => _typeNameIn(type),
        _ => null,
      };

  /// The edit that names [type] in the dot shorthand that the variable is
  /// assigned, or `null` when the value isn't a dot shorthand, or would infer
  /// its type arguments without [type].
  ({SourceRange range, String text})? _typeNameIn(NamedType type) {
    final name = '${type.importPrefix?.toSource() ?? ''}${type.name.lexeme}';
    return switch (_value) {
      final DotShorthandConstructorInvocation call
          when type.typeArguments != null ||
              _hasNoTypeArguments(call.staticType) =>
        (
          range: call.constructorName.name == 'new'
              ? range.startEnd(call.period, call.constructorName)
              : SourceRange(call.period.offset, 0),
          text: '$name${type.typeArguments?.toSource() ?? ''}',
        ),
      final DotShorthandInvocation call when !_infersTypeArguments(call) => (
        range: SourceRange(call.period.offset, 0),
        text: name,
      ),
      DotShorthandPropertyAccess(:final period) => (
        range: SourceRange(period.offset, 0),
        text: name,
      ),
      _ => null,
    };
  }

  /// The declaration in the `try` block, such as `final x = …` or
  /// `int? x;`.
  String get replacement => assignment == null
      ? statement.toSource()
      : '$keywords ${variable.name.lexeme} = …';

  /// Whether the fix can move the declaration without losing a comment or an
  /// annotation, or changing the type of the variable. A variable declared
  /// without a type gets the type of its constant, or `dynamic` without one,
  /// which `final x = …` keeps only when the assigned value has that type and
  /// doesn't take it from the declaration.
  bool get canBeFixed {
    if (statement.variables.metadata.isNotEmpty || _hasComments(statement)) {
      return false;
    }
    if (assignment == null) {
      return true;
    }
    if (statement.variables.type case final type?) {
      // The type after the assignment can't be written by dropping a `?` when
      // the declared type is an alias such as `typedef MaybeInt = int?;`.
      return type.question != null ||
          _typeIsInferred(type) ||
          _typeAfterAssignment(type) == type.type;
    }
    final type = variable.declaredFragment?.element.type;
    return _value.staticType == type &&
        (type is DynamicType || _hasOwnType(_value));
  }

  /// The move of [variable], or `null` when [variable] can't move into a
  /// `try` block as [PreferDeclarationInTry] describes.
  static DeclarationMove? of(VariableDeclaration variable) {
    if (variable
        case VariableDeclaration(
          parent: VariableDeclarationList(
            isConst: false,
            :final variables,
            parent: final VariableDeclarationStatement statement,
          ),
        )
        when variables.every(
          (variable) => switch (variable.initializer) {
            final value? => isConstant(value),
            null => true,
          },
        )) {
      final later = switch (statement.parent) {
        Block(:final statements) || SwitchMember(:final statements) =>
          statements.skip(statements.indexOf(statement) + 1),
        _ => const <Statement>[],
      };
      final uses = [
        for (final variable in variables)
          if (variable.declaredFragment?.element case final element?)
            _Uses(element)..visitAll(later),
      ];
      final nodes = [
        for (final use in uses) ...<AstNode>[...use.writes, ...use.reads],
      ];
      if (_firstUseInTry(later, nodes) case final firstUse?) {
        return ._(
          statement,
          variable,
          firstUse,
          variables.length == 1 ? _declaringAssignment(firstUse, nodes) : null,
          isOnlyWrite: uses.first.writes.length == 1,
        );
      }
    }
    return null;
  }
}

/// The statement of a `try` block in [statements] that holds the first of
/// [uses], or `null` when that `try` block doesn't hold all of [uses].
Statement? _firstUseInTry(Iterable<Statement> statements, List<AstNode> uses) {
  final first = uses.sortedBy<num>((use) => use.offset).firstOrNull;
  if (first == null) {
    return null;
  }
  if (statements.firstWhereOrNull((next) => _contains(next, first))
      case TryStatement(:final body)
      when uses.every((use) => _contains(body, use))) {
    return body.statements.firstWhere((next) => _contains(next, first));
  }
  return null;
}

/// Returns [statement] when it is `x = …;` and none of [uses] but its
/// assignment is part of it, so that it can declare `x`.
ExpressionStatement? _declaringAssignment(
  Statement statement,
  List<AstNode> uses,
) => switch (statement) {
  ExpressionStatement(
    expression: AssignmentExpression(
      operator: Token(type: .EQ),
      leftHandSide: SimpleIdentifier(),
    ),
  )
      when uses.every(
        (use) => use == statement.expression || use.offset >= statement.end,
      ) =>
    statement,
  _ => null,
};

/// Whether [node] lies within [outer].
bool _contains(AstNode outer, AstNode node) =>
    node.offset >= outer.offset && node.end <= outer.end;

/// Whether the static type of [value] doesn't depend on the type that the
/// context expects. A generic call, a collection literal, a dot shorthand and
/// a conditional expression may take their type from the context, and an
/// expression of a kind that isn't listed here is taken to depend on it.
bool _hasOwnType(Expression value) => switch (value) {
  // A dot shorthand names a member of the type that the context expects.
  DotShorthandInvocation() ||
  DotShorthandConstructorInvocation() ||
  DotShorthandPropertyAccess() => false,
  ParenthesizedExpression(:final expression) ||
  AwaitExpression(:final expression) ||
  PostfixExpression(operator: Token(type: .BANG), operand: final expression) ||
  PrefixExpression(operand: final expression) => _hasOwnType(expression),
  BinaryExpression(:final operator, :final leftOperand, :final rightOperand)
      when operator.type != .QUESTION_QUESTION =>
    _hasOwnType(leftOperand) && _hasOwnType(rightOperand),
  // An integer literal is a double where a double is expected.
  IntegerLiteral(:final staticType) => staticType?.isDartCoreInt ?? false,
  BooleanLiteral() ||
  DoubleLiteral() ||
  StringLiteral() ||
  AsExpression() ||
  IsExpression() ||
  Identifier() ||
  PropertyAccess() => true,
  final InvocationExpression call => !_infersTypeArguments(call),
  InstanceCreationExpression(:final constructorName, :final staticType) =>
    constructorName.type.typeArguments != null ||
        _hasNoTypeArguments(staticType),
  _ => false,
};

/// Whether [call] infers type arguments, which it can take from the type that
/// the context expects, as `read()` does for `T read<T>()`.
bool _infersTypeArguments(InvocationExpression call) =>
    call.typeArguments == null && (call.typeArgumentTypes?.isNotEmpty ?? true);

/// Whether [type] is a class type without type arguments, such as `Box`, so
/// that a call of its constructor infers none.
bool _hasNoTypeArguments(DartType? type) =>
    type is InterfaceType && type.typeArguments.isEmpty;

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

  /// Visits each of [statements].
  void visitAll(Iterable<Statement> statements) {
    for (final statement in statements) {
      statement.accept(this);
    }
  }

  void _addWrite(CompoundAssignmentExpression node) {
    if (node.writeElement == element) {
      writes.add(node);
    }
  }
}
