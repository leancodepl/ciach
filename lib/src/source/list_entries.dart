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

import 'package:ciach/src/source/dart_tokens.dart';
import 'package:ciach/src/source/declaration_tokens.dart';
import 'package:ciach/src/source/list_cuts.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Range;

/// A parameter list or an argument list.
final class ListEntries {
  ListEntries._(
    this._sources,
    this.path,
    this._open,
    this._outer, [
    this._inGroup = const [],
  ]);

  final SourceIndex _sources;

  /// The file that the list is in.
  final String path;

  /// The `(` of the list.
  final Token _open;

  /// The entries of the list, in which a group of parameters in `[…]` or `{…}`
  /// counts as one, the last.
  final List<TokenRange> _outer;

  /// The parameters in the group.
  final List<TokenRange> _inGroup;

  /// Each parameter or argument, in source order.
  late final List<TokenRange> entries = _inGroup.isEmpty
      ? _outer
      : [..._outer.take(_outer.length - 1), ..._inGroup];

  /// The range of the list, with its `(` and `)`.
  Range get range =>
      _sources.rangeBetween(path, _open.offset, _open.partner!.end);

  /// The range of [entry], with its doc comment.
  Range rangeOf(TokenRange entry) => _sources.rangeBetween(
    path,
    entry.first.offsetWithDocComment,
    entry.last.end,
  );

  /// Whether a comment is in the list but not in one of its [entries]. The
  /// removal of an entry could cut such a comment in two, or leave it at
  /// another entry.
  bool get hasCommentBetween => _sources
      .tokens(path)
      .between(_open.end, _open.partner!.end)
      .expand((token) => token.comments)
      .any(
        (comment) => entries.none(
          (entry) =>
              entry.first.offsetWithDocComment <= comment.offset &&
              comment.offset < entry.last.end,
        ),
      );

  /// Returns, for each entry in [removed], the range that `--remove` deletes to
  /// remove them all.
  ///
  /// Entries go with their commas, as [listCuts] says. A parameter group whose
  /// entries all go goes with its brackets, and when every entry goes, the list
  /// keeps only its `(` and `)`.
  Map<TokenRange, Range> removalRanges(Set<TokenRange> removed) {
    Map<TokenRange, Range> cuts(
      List<TokenRange> items,
      Set<TokenRange> removed,
    ) => {
      for (final (removed: group, :cut) in listCuts(
        items,
        rangeOf: rangeOf,
        isRemoved: removed.contains,
      ))
        for (final item in group)
          item:
              cut ??
              _sources.rangeBetween(path, _open.end, _open.partner!.offset),
    };

    if (_inGroup.isEmpty || !_inGroup.every(removed.contains)) {
      return {...cuts(_outer, removed), ...cuts(_inGroup, removed)};
    }
    final outer = cuts(_outer, {...removed, _outer.last});
    return {...outer, for (final entry in _inGroup) entry: outer[_outer.last]!};
  }
}

extension ListSyntax on SourceIndex {
  /// Returns the parameter list in [path] that starts with the `(` at [open].
  ListEntries parameterEntriesOf(String path, Token open) {
    final entries = splitAtCommas(open.inside).toList();
    // A group is the last entry of the list: `int a, [int b = 0]`.
    final group = entries.lastOrNull?.first;
    return ._(this, path, open, entries, [
      if (group != null && group.isAny(const {'[', '{'}))
        ...splitAtCommas(group.inside),
    ]);
  }

  /// Returns the argument list in [path] that starts with the `(` at [open].
  ListEntries argumentEntriesOf(String path, Token open) => ._(
    this,
    path,
    open,
    splitAtCommas(open.inside, areExpressions: true).toList(),
  );
}
