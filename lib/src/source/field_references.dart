/*
 * AI-Provenance:
 *   harness: Claude Code
 */

/// Tells the references that set a field, or copy it into the same field, from
/// the ones that read it, by the server's semantic tokens and selection ranges
/// cached in [SourceIndex].
library;

import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/source/comment_stripping.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location, Range, SelectionRange;

extension FieldReferences on SourceIndex {
  /// Whether [ref], a reference to a field, may set or copy the field, by the
  /// token at its name and the text after it. When this is false, [setsField]
  /// and [copiesField] are false too, and need no selection range.
  bool maySetOrCopyField(Location ref) {
    if (_isSetByToken(ref)) {
      return true;
    }
    final path = SourceIndex.pathOf(ref.uri);
    final end = offsetOf(path, ref.range.end);
    if (end == null || _tokenAt(ref)?.type != 'property') {
      return false;
    }
    final text = content(path);
    final next = nextNonWhitespace(text, end);
    return next != null &&
        (const {',', ')', ';', ':'}.contains(text[next]) ||
            _assignment.matchAsPrefix(text, next) != null);
  }

  /// Whether [ref], a reference to a field, only sets the field: `this.x` and
  /// `super.x` in a parameter list, `x = 1` in an initializer list, the name
  /// of an argument, as in `A(x: 1)`, and an assignment whose value nothing
  /// uses, such as `a.x = 1;` or `x++;`.
  ///
  /// `x ??= 1;` reads the field to decide whether to set it. Needs the
  /// selection range at [ref].
  bool setsField(Location ref) =>
      _isSetByToken(ref) || _isAssignmentStatement(ref);

  /// Whether [ref], a reference to a field, only copies its value into the
  /// same field, as `this.x` does in `A(x: x ?? this.x)` and `other.x` does in
  /// `x = other.x;`. [setters] are the references that [setsField] accepts.
  /// Needs the selection range at [ref].
  ///
  /// A positional argument counts as a read, because it doesn't name the field
  /// that it sets.
  bool copiesField(Location ref, Set<Location> setters) {
    final path = SourceIndex.pathOf(ref.uri);
    if (_tokenAt(ref)?.type != 'property') {
      return false;
    }
    var node = selectionRangeAt(path, ref.range.start);
    while (node != null) {
      final parent = node.parent;
      final around = _textAround(path, node);
      if (parent == null || around == null) {
        return false;
      }
      final (:before, :after) = around;
      if (after.isEmpty && _isValueOfSetter(path, node, parent, setters)) {
        return true;
      }
      // The value of [parent] is the value of [node] or doesn't depend on it.
      final passesOn = switch (after) {
        '' =>
          before.isEmpty ||
              before.endsWith('.') ||
              before.endsWith('??') ||
              (before.endsWith(':') && before.contains('?')),
        _ =>
          after.startsWith(':') &&
              before.endsWith('?') &&
              !before.endsWith('??'),
      };
      if (!passesOn) {
        return false;
      }
      node = parent;
    }
    return false;
  }

  /// `=`, a compound assignment other than `??=`, `++` or `--`.
  static final _assignment = RegExp(
    r'=(?![=>])|(?:[-+*/%&|^]|~/|<<|>>>?)=|\+\+|--',
  );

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
    final path = SourceIndex.pathOf(ref.uri);
    var target = selectionRangeAt(path, ref.range.start);
    // The largest node that ends with the name: `a.x` in `a.x = 1`, and all of
    // `++a.x`.
    while (target?.parent?.range.end == ref.range.end) {
      target = target?.parent;
    }
    final assignment = target?.parent;
    if (target == null || assignment == null) {
      return false;
    }
    if (_startsWith(path, target.range, _prefixStep)) {
      return _isStatement(path, target);
    }
    final operator = _textAround(path, target)?.after;
    return operator != null &&
        _assignment.matchAsPrefix(operator) != null &&
        (_startsWith(path, assignment.range, _cascade) ||
            _isStatement(path, assignment));
  }

  static final _cascade = RegExp(r'\??\.\.');
  static final _prefixStep = RegExp(r'\+\+|--');

  bool _startsWith(String path, Range range, RegExp pattern) =>
      textOf(path, range)?.startsWith(pattern) ?? false;

  /// Whether [expression] is a statement of its own, so nothing uses its value.
  bool _isStatement(String path, SelectionRange expression) =>
      _textAround(path, expression) == (before: '', after: ';');

  /// Whether [parent] sets the field to the value of [node], its last child:
  /// the argument `x: value`, or the assignment `x = value`.
  bool _isValueOfSetter(
    String path,
    SelectionRange node,
    SelectionRange parent,
    Set<Location> setters,
  ) => setters.any(
    (setter) =>
        SourceIndex.pathOf(setter.uri) == path &&
        parent.range.contains(setter.range.start) &&
        setter.range.end.atOrBefore(node.range.start) &&
        const {':', '='}.contains(
          textOf(
            path,
            .new(start: setter.range.end, end: node.range.start),
          )?.trim(),
        ),
  );

  /// Returns the text of [node]'s parent before and after [node], without the
  /// whitespace around it, or `null` when [node] has no parent.
  ({String before, String after})? _textAround(
    String path,
    SelectionRange node,
  ) {
    final parent = node.parent?.range;
    if (parent == null) {
      return null;
    }
    return switch ((
      textOf(path, .new(start: parent.start, end: node.range.start)),
      textOf(path, .new(start: node.range.end, end: parent.end)),
    )) {
      (final before?, final after?) => (
        before: before.trim(),
        after: after.trim(),
      ),
      _ => null,
    };
  }
}
