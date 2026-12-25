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

import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/source/list_cuts.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Position, Range;

/// A parameter or an argument in a list. A parameter in `[…]` or `{…}` also
/// has the range of that group, brackets included.
final class ListEntry {
  const ListEntry(this.range, {this.group, this.isNamed = false});

  final Range range;
  final Range? group;

  /// Whether this is a parameter in `{…}`.
  final bool isNamed;

  @override
  bool operator ==(Object other) =>
      other is ListEntry &&
      other.range == range &&
      other.group == group &&
      other.isNamed == isNamed;

  @override
  int get hashCode => Object.hash(range, group, isNamed);

  @override
  String toString() => 'ListEntry($range, group: $group, isNamed: $isNamed)';
}

extension ListEntries on SourceIndex {
  /// Returns the entries of the parameter or argument list [list] in [path],
  /// which starts with `(` and ends with `)`, in source order.
  ///
  /// Returns `null` when anything other than whitespace and one comma stands
  /// between two entries, such as a comment or an argument without a token,
  /// like `[]`. The brackets of a parameter group are allowed only with
  /// [isParameterList]. With [ignoresComments], comments are allowed too. A
  /// removal must not use that, because it could cut a comment in two.
  /// Needs the selection range at the start of every token in [list].
  List<ListEntry>? entriesOf(
    String path,
    Range list, {
    required bool isParameterList,
    bool ignoresComments = false,
  }) {
    final text = ignoresComments
        ? contentWithoutCommentsIn(path, list)
        : content(path);
    // Every entry holds a token, such as a parameter's name or an argument's
    // literal, so the children of the list around the tokens are its entries.
    final nodes = semanticTokens(path)?.let(
      (tokens) => childrenAt(path, list, [
        for (final token in tokens.between(list.start, list.end))
          // Only the text of an ignored comment is blank.
          if (text[offsetOf(path, token.start)!].trim().isNotEmpty) token.start,
      ]),
    );
    final inside = _inside(list);
    final from = offsetOf(path, inside.start);
    final to = offsetOf(path, inside.end);
    if (nodes == null || from == null || to == null) {
      return null;
    }
    final group = _groupAround(
      text,
      [
        for (final node in nodes)
          (start: offsetOf(path, node.start)!, end: offsetOf(path, node.end)!),
      ],
      (start: from, end: to),
      isParameterList: isParameterList,
    );
    if (group == null) {
      return null;
    }
    final (:firstInGroup, :brackets) = group;
    final groupRange = brackets?.let(
      (brackets) => Range(
        start: positionOf(path, brackets.start),
        end: positionOf(path, brackets.end),
      ),
    );
    final isNamed = brackets != null && text[brackets.start] == '{';
    return [
      for (final (i, node) in nodes.indexed)
        if (i >= firstInGroup)
          .new(node, group: groupRange, isNamed: isNamed)
        else
          .new(node),
    ];
  }
}

/// Returns, for the index of each entry in [removed], the range that
/// `--remove` deletes to remove the [entries] at those indices from [list].
///
/// Entries go with their commas, as [listCuts] says. A parameter group whose
/// entries all go goes with its brackets, and when every entry goes, the list
/// keeps only its `(` and `)`.
Map<int, Range> removalRanges(
  Range list,
  List<ListEntry> entries,
  Set<int> removed,
) {
  final group = entries.lastOrNull?.group;
  final inGroup = [
    for (final (i, entry) in entries.indexed)
      if (entry.group != null) i,
  ];
  final isGroupRemoved = inGroup.isNotEmpty && inGroup.every(removed.contains);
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
      for (final (i, entry) in entries.indexed)
        if (entry.group == null) (entry.range, [i]),
      if (group != null) (group, inGroup),
    ], _inside(list)),
    if (group != null && !isGroupRemoved)
      ...cuts([
        for (final i in inGroup) (entries[i].range, [i]),
      ], group),
  };
}

/// The range between the `(` and the `)` of [list].
Range _inside(Range list) =>
    .new(start: _shifted(list.start, 1), end: _shifted(list.end, -1));

/// The position [characters] after [position] on the same line.
Position _shifted(Position position, int characters) =>
    .new(line: position.line, character: position.character + characters);

/// Returns where the parameter group among [nodes] starts and the offsets of
/// its brackets, or `null` when the text around [nodes] in [inside] holds
/// anything but whitespace, one comma between two nodes, a trailing comma,
/// and the brackets of a group. `brackets` is `null` for a list without a
/// group.
///
/// For example, the text around the nodes of `(int a, [int b = 0])`, without
/// whitespace, is `''`, `',['` and `']'`.
({int firstInGroup, ({int start, int end})? brackets})? _groupAround(
  String content,
  List<({int start, int end})> nodes,
  ({int start, int end}) inside, {
  required bool isParameterList,
}) {
  int? open;
  var firstInGroup = nodes.length;
  for (var i = 0; i <= nodes.length; i++) {
    final from = i == 0 ? inside.start : nodes[i - 1].end;
    final to = i == nodes.length ? inside.end : nodes[i].start;
    final marks = _nonWhitespaceBetween(content, from, to);
    final text = marks.map((at) => content[at]).join();
    final isFirst = i == 0;
    final isLast = i == nodes.length;
    switch (text) {
      case '' when isFirst || isLast:
      case ',' when !isFirst:
        break;
      case '[' || '{' || ',[' || ',{'
          when isParameterList &&
              open == null &&
              !isLast &&
              isFirst == (text.length == 1):
        open = marks.last;
        firstInGroup = i;
      case ']' || ',]' || '}' || ',}'
          when isLast &&
              open != null &&
              content[open] == (text.endsWith(']') ? '[' : '{'):
        return (
          firstInGroup: firstInGroup,
          brackets: (start: open, end: marks.last + 1),
        );
      default:
        return null;
    }
  }
  return open == null ? (firstInGroup: firstInGroup, brackets: null) : null;
}

/// The offsets of the characters from [from] to [to] in [content] that
/// aren't whitespace.
List<int> _nonWhitespaceBetween(String content, int from, int to) => [
  for (var at = from; at < to; at++)
    if (content[at].trim().isNotEmpty) at,
];
