/*
 * AI-Provenance:
 *   harness: Claude Code
 */

/// Tells the references that set a field, or copy it into the same field, from
/// the ones that read it, by the server's semantic tokens and the parsed
/// files cached in [SourceIndex].
library;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/source/dart_syntax.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location;

extension FieldReferences on SourceIndex {
  /// Whether [ref], a reference to a field, may set or copy the field, by the
  /// token at its name and the one after it. When this is false, [setsField]
  /// and [copiesField] are false too.
  bool maySetOrCopyField(Location ref) {
    if (_isSetByToken(ref)) {
      return true;
    }
    if (_tokenAt(ref)?.type != 'property') {
      return false;
    }
    final next = _offsetOf(ref)?.let(_syntaxOf(ref).tokenAt)?.next?.type;
    return next != null &&
        (_isAssignment(next) ||
            const {
              TokenType.COMMA,
              TokenType.CLOSE_PAREN,
              TokenType.SEMICOLON,
              TokenType.COLON,
            }.contains(next));
  }

  /// Whether [ref], a reference to a field `x`, only sets it: `this.x` and
  /// `super.x` in a parameter list, `x = 1` in an initializer list, the name
  /// of an argument, as in `A(x: 1)`, and an assignment whose value nothing
  /// uses, such as `a.x = 1;` or `x++;`.
  ///
  /// `x ??= 1;` reads the field to decide whether to set it.
  bool setsField(Location ref) =>
      _isSetByToken(ref) || _isAssignmentStatement(ref);

  /// Whether [ref], a reference to a field `x`, only copies its value into the
  /// same field, as `this.x` does in `A(x: x ?? this.x)` and `other.x` does in
  /// `x = other.x;`. [setters] are the references that [setsField] accepts.
  ///
  /// A positional argument counts as a read, because it doesn't name the field
  /// that it sets.
  bool copiesField(Location ref, Set<Location> setters) {
    if (_tokenAt(ref)?.type != 'property') {
      return false;
    }
    final setterOffsets = {
      for (final setter in setters)
        if (setter.uri == ref.uri) ?_offsetOf(setter),
    };
    var node = _nodeAt(ref);
    while (node != null) {
      if (_isValueOfSetter(node, setterOffsets)) {
        return true;
      }
      node = _passesOnValue(node) ? node.parent : null;
    }
    return false;
  }

  CompilationUnit _syntaxOf(Location ref) =>
      syntax(SourceIndex.pathOf(ref.uri));

  int? _offsetOf(Location ref) =>
      offsetOf(SourceIndex.pathOf(ref.uri), ref.range.start);

  AstNode? _nodeAt(Location ref) => _offsetOf(
    ref,
  )?.let((offset) => _syntaxOf(ref).nodeCovering(offset: offset));

  SemanticToken? _tokenAt(Location ref) =>
      semanticTokens(SourceIndex.pathOf(ref.uri))?.startingAt(ref.range.start);

  /// Whether the token at [ref] alone says that it sets the field. The server
  /// marks `x` as an instance variable in `this.x` and in an initializer list,
  /// and as a property where code reads or assigns the field.
  bool _isSetByToken(Location ref) => switch (_tokenAt(ref)) {
    SemanticToken(type: 'variable', :final modifiers) => modifiers.contains(
      'instance',
    ),
    SemanticToken(type: 'parameter', :final modifiers) => modifiers.any(
      const {'label', 'declaration'}.contains,
    ),
    _ => false,
  };

  bool _isAssignmentStatement(Location ref) {
    final name = _nodeAt(ref);
    // All of `a.x` in `a.x = 1`.
    final target = switch (name?.parent) {
      final PrefixedIdentifier access when access.identifier == name => access,
      final PropertyAccess access when access.propertyName == name => access,
      _ => name,
    };
    final assignment = target?.parent;
    final operator = switch (assignment) {
      AssignmentExpression(:final leftHandSide, :final operator)
          when leftHandSide == target =>
        operator,
      PrefixExpression(:final operator) ||
      PostfixExpression(:final operator) => operator,
      _ => null,
    };
    return operator != null &&
        _isAssignment(operator.type) &&
        switch (assignment?.parent) {
          ExpressionStatement() => true,
          CascadeExpression(:final target) => target != assignment,
          _ => false,
        };
  }

  /// Whether [operator] sets its operand without a condition: `=`, a compound
  /// assignment other than `??=`, `++` or `--`.
  static bool _isAssignment(TokenType operator) =>
      operator.isIncrementOperator ||
      operator.isAssignmentOperator && operator != .QUESTION_QUESTION_EQ;

  /// Whether the value of [node]'s parent is the value of [node] or doesn't
  /// depend on it.
  static bool _passesOnValue(AstNode node) => switch (node.parent) {
    PrefixedIdentifier(:final identifier) => identifier == node,
    PropertyAccess(:final propertyName) => propertyName == node,
    BinaryExpression(
      operator: Token(type: .QUESTION_QUESTION),
      :final rightOperand,
    ) =>
      rightOperand == node,
    ConditionalExpression(:final condition) => condition != node,
    _ => false,
  };

  /// Whether [node] is all of the value that one of the names at
  /// [setterOffsets] is set to: by the argument `x: value`, or by the
  /// assignment `x = value`.
  static bool _isValueOfSetter(AstNode node, Set<int> setterOffsets) {
    final operator = node.beginToken.previous;
    return node.end == node.parent?.end &&
        (operator?.type == .COLON || operator?.type == .EQ) &&
        setterOffsets.contains(operator?.previous?.offset);
  }
}
