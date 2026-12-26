/*
 * AI-Provenance:
 *   harness: Claude Code
 */

/// Tells the references that set a field, or copy it into the same field, from
/// the ones that read it, by the server's semantic tokens and the code
/// cached in [SourceIndex].
library;

import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/source/dart_tokens.dart';
import 'package:ciach/src/source/member_access.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:collection/collection.dart';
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
    final next = tokenAtRef(ref)?.next;
    return next != null &&
        (next.isAny(_assignments) || next.isAny(const {',', ')', ';', ':'}));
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
    final name = tokenAtRef(ref);
    final operator = name?.previousSiblings.firstWhereOrNull(
      (token) =>
          token.isAny(const {':', '='}) &&
          setterOffsets.contains(token.previous?.offset),
    );
    return operator != null && _isPassedOnBy(_valueAfter(operator), name!);
  }

  int? _offsetOf(Location ref) =>
      offsetOf(SourceIndex.pathOf(ref.uri), ref.range.start);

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
    final name = tokenAtRef(ref);
    if (name == null) {
      return false;
    }
    final start = name.accessStart;
    final before = start.previous;
    if (name.next?.isAny(_assignments) ?? false) {
      return (before?.isAny(const {'..', '?..'}) ?? false) ||
          _startsStatement(start);
    }
    return before != null &&
        before.isAny(const {'++', '--'}) &&
        name.next?.lexeme == ';' &&
        _startsStatement(before);
  }
}

/// The operators that set their operand without a condition: all assignments
/// except `??=`.
const _assignments = {
  ...{'=', '+=', '-=', '*=', '/=', '~/=', '%=', '&=', '|=', '^='},
  ...{'<<=', '>>=', '>>>=', '++', '--'},
};

/// Whether an expression statement starts with [token]: it is the first one
/// after another statement or a condition, and a `;` ends it.
bool _startsStatement(Token token) =>
    switch (token.previous) {
      null => false,
      Token(lexeme: '{' || '}' || ';' || 'else' || 'do') => true,
      // `if (a) x = 1;`
      Token(lexeme: ')', partner: Token(:final previous?)) => previous.isAny(
        const {'if', 'for', 'while'},
      ),
      // `case 1: x = 1;`, unlike `a ? b : x = 1;`
      Token(lexeme: ':') && final colon =>
        colon.previousSiblings
                .firstWhereOrNull(
                  (token) =>
                      token.isAny(const {'case', 'default', '?', ';', '}'}),
                )
                ?.isAny(const {'case', 'default'}) ??
            false,
      _ => false,
    } &&
    token.siblings.any((token) => token.lexeme == ';');

/// The tokens of the value after [operator], without those in brackets.
List<Token> _valueAfter(Token operator) => [
  ...?operator.sibling?.siblings.takeWhile(
    (token) => !token.isAny(const {',', ';', '{'}),
  ),
];

/// Whether [value] is the member access that ends with [name], or an expression
/// that can have its value unchanged: the right operand of `??`, or a branch of
/// a conditional expression.
bool _isPassedOnBy(List<Token> value, Token name) {
  final question = value.indexWhere((token) => token.lexeme == '?');
  if (question != -1) {
    final colon = _colonOf(value, question);
    return colon != -1 &&
        (_isPassedOnBy(value.sublist(question + 1, colon), name) ||
            _isPassedOnBy(value.sublist(colon + 1), name));
  }
  final operand = value.sublist(
    value.lastIndexWhere((token) => token.lexeme == '??') + 1,
  );
  return operand.firstOrNull == name.accessStart && operand.last == name;
}

/// The index in [value] of the `:` that belongs to the `?` at [question], or -1.
int _colonOf(List<Token> value, int question) {
  var depth = 0;
  for (var i = question; i < value.length; i++) {
    depth += switch (value[i].lexeme) {
      '?' => 1,
      ':' => -1,
      _ => 0,
    };
    if (depth == 0) {
      return i;
    }
  }
  return -1;
}
