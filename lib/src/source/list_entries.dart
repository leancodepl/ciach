/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 *   plugins:
 *     - lean-ai-provenance
 *   skills:
 *     - mark-ai-provenance
 */

/// The entries of a parameter list or an argument list, and the text that
/// `--remove` deletes to remove some of them.
library;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:ciach/src/source/dart_syntax.dart';
import 'package:ciach/src/source/list_cuts.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Position, Range;

/// The parameters in `[…]` or `{…}`: the range of the group with its brackets,
/// and the index of its first parameter in the list.
typedef ParameterGroup = ({Range range, int first});

/// A parameter list or an argument list.
final class ListEntries {
  const ListEntries({
    required this.range,
    required this.entries,
    required this.hasCommentBetween,
    this.group,
  });

  /// The range of the list, with its `(` and `)`.
  final Range range;

  /// The range of each parameter or argument, in source order.
  final List<Range> entries;

  /// Whether a comment is in the list but not in one of its [entries]. The
  /// removal of an entry could cut such a comment in two, or leave it at
  /// another entry.
  final bool hasCommentBetween;

  final ParameterGroup? group;

  /// Returns, for the index of each entry in [removed], the range that
  /// `--remove` deletes to remove the entries at those indices.
  ///
  /// Entries go with their commas, as [listCuts] says. A parameter group whose
  /// entries all go goes with its brackets, and when every entry goes, the list
  /// keeps only its `(` and `)`.
  Map<int, Range> removalRanges(Set<int> removed) {
    final firstInGroup = group?.first ?? entries.length;
    final inGroup = [for (var i = firstInGroup; i < entries.length; i++) i];
    final isGroupRemoved = inGroup.every(removed.contains);
    Map<int, Range> cuts(List<(Range, List<int>)> items, Range whole) {
      final removedItems = {
        for (final (range, indices) in items)
          if (indices.every(removed.contains)) range,
      };
      return {
        for (final (:start, :end, :cut) in listCuts([
          for (final (range, _) in items) range,
        ], removedItems.contains))
          for (final (_, indices) in items.sublist(start, end))
            for (final index in indices) index: cut ?? whole,
      };
    }

    return {
      // The group counts as one entry of the list.
      ...cuts([
        for (final (i, entry) in entries.take(firstInGroup).indexed)
          (entry, [i]),
        if (group case final group?) (group.range, inGroup),
      ], _inside(range)),
      if (group case final group? when !isGroupRemoved)
        ...cuts([
          for (final i in inGroup) (entries[i], [i]),
        ], group.range),
    };
  }
}

extension ListSyntax on SourceIndex {
  /// Returns the parameter list [list] of the file at [path].
  ListEntries parameterEntriesOf(String path, FormalParameterList list) {
    final first = list.parameters.indexWhere((p) => !p.isRequiredPositional);
    return _entriesOf(
      path,
      list.leftParenthesis,
      list.parameters,
      list.rightParenthesis,
      group: switch ((list.leftDelimiter, list.rightDelimiter)) {
        (final open?, final close?) => (
          range: .new(
            start: rangeOf(path, open).start,
            end: rangeOf(path, close).end,
          ),
          first: first,
        ),
        _ => null,
      },
    );
  }

  /// Returns the argument list [list] of the file at [path].
  ListEntries argumentEntriesOf(String path, ArgumentList list) => _entriesOf(
    path,
    list.leftParenthesis,
    list.arguments,
    list.rightParenthesis,
  );

  ListEntries _entriesOf(
    String path,
    Token open,
    List<AstNode> entries,
    Token close, {
    ParameterGroup? group,
  }) => .new(
    range: .new(
      start: rangeOf(path, open).start,
      end: rangeOf(path, close).end,
    ),
    entries: [for (final entry in entries) rangeOf(path, entry)],
    hasCommentBetween: commentsBetween(open, close).any(
      (comment) => entries.none(
        (entry) => entry.offset <= comment.offset && comment.offset < entry.end,
      ),
    ),
    group: group,
  );
}

/// The range between the `(` and the `)` of [list].
Range _inside(Range list) =>
    .new(start: _shifted(list.start, 1), end: _shifted(list.end, -1));

/// The position [characters] after [position] on the same line.
Position _shifted(Position position, int characters) =>
    .new(line: position.line, character: position.character + characters);
