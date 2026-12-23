/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/source/list_entries.dart';
import 'package:ciach/src/source/parameters.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location, Range;

/// The arguments of a call in `path`, in `list`: the index of each named one
/// by its name, and the indices of the positional ones in order.
typedef Arguments = ({
  String path,
  Range list,
  List<ListEntry> entries,
  Map<String, int> named,
  List<int> positional,
});

extension CallArguments on SourceIndex {
  /// The arguments of [call], or `null` when they can't be read. Needs the
  /// selection ranges that `ReferenceFetch.fetchArguments` fetches.
  Arguments? argumentsOf(Location call) {
    final path = SourceIndex.pathOf(call.uri);
    final list = argumentListOf(call);
    final entries = list?.let(
      (list) => entriesOf(path, list, isParameterList: false),
    );
    if (list == null || entries == null) {
      return null;
    }
    final labels = [
      for (final entry in entries) labelOf(path, entry.range)?.text,
    ];
    return (
      path: path,
      list: list,
      entries: entries,
      named: {for (final (i, label) in labels.indexed) ?label: i},
      positional: [
        for (final (i, label) in labels.indexed)
          if (label == null) i,
      ],
    );
  }

  /// The name of the named argument [argument] in [path], such as `tag` in
  /// `tag: 1`.
  SemanticToken? labelOf(String path, Range argument) =>
      switch (semanticTokens(path)?.startingAt(argument.start)) {
        final token? when token.modifiers.contains('label') => token,
        _ => null,
      };
}
