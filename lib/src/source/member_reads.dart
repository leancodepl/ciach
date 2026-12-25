/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location, Position;

/// Finds what code reads a member of: the value before a `.`, or the value that
/// a pattern matches.
extension MemberReads on SourceIndex {
  /// Returns the end of the expression whose member the name at [ref] reads,
  /// such as the end of `a.b` for `c` in `a.b.c` or `a.b?.c`, or `null` when
  /// nothing comes before the name.
  Position? receiverEndOf(Location ref) {
    final name = nodeAtRef(ref);
    final receiver = switch (name?.parent) {
      PrefixedIdentifier(:final prefix, :final identifier)
          when identifier == name =>
        prefix,
      PropertyAccess(:final realTarget, :final propertyName)
          when propertyName == name =>
        realTarget,
      _ => null,
    };
    return receiver?.let(
      (receiver) => rangeOf(SourceIndex.pathOf(ref.uri), receiver).end,
    );
  }

  /// Whether [ref] is in a field of an object or record pattern, such as
  /// `index: 1` in `Status(index: 1)`. Also true when the syntax of its file is
  /// unknown.
  bool isInPatternField(Location ref) =>
      nodeAtRef(
        ref,
      )?.let((node) => node.thisOrAncestorOfType<PatternField>() != null) ??
      true;

  /// Returns the position of each [name] before the `:` of a pattern field in
  /// the file at [path], as in `Status(index: 1)`.
  Iterable<Position> patternFieldsNamed(String name, String path) {
    final names = _PatternFieldNames();
    syntax(path).accept(names);
    return [
      for (final field in names.names)
        if (field.name case final token? when token.lexeme == name)
          rangeOf(path, token).start,
    ];
  }
}

final class _PatternFieldNames extends RecursiveAstVisitor<void> {
  final names = <PatternFieldName>[];

  @override
  void visitPatternFieldName(PatternFieldName node) => names.add(node);
}
