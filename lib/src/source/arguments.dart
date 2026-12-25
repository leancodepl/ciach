/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:analyzer/dart/ast/ast.dart';
import 'package:ciach/src/source/dart_syntax.dart';
import 'package:ciach/src/source/list_entries.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location;

/// The arguments of a call in `path`: the index of each named one by its name,
/// and the indices of the positional ones in order.
typedef Arguments = ({
  String path,
  ListEntries list,
  Map<String, int> named,
  List<int> positional,
});

extension CallArguments on SourceIndex {
  /// Returns the arguments of the call at [ref], or `null` when [ref] doesn't
  /// call what it names, as in `f(1)`, `c.m(1)` or `C.named(1)`, but tears it
  /// off, as in `list.forEach(f)`, `C.new` or `f<int>`.
  ///
  /// Also returns `null` when the syntax of the file is unknown.
  Arguments? argumentsOf(Location ref) {
    final path = SourceIndex.pathOf(ref.uri);
    final list = _argumentListAfter(ref);
    if (list == null) {
      return null;
    }
    final labels = [
      for (final argument in list.arguments) labelOf(argument)?.lexeme,
    ];
    return (
      path: path,
      list: argumentEntriesOf(path, list),
      named: {for (final (i, label) in labels.indexed) ?label: i},
      positional: [
        for (final (i, label) in labels.indexed)
          if (label == null) i,
      ],
    );
  }

  /// Returns the argument list that follows [ref] and its type arguments.
  ArgumentList? _argumentListAfter(Location ref) {
    final path = SourceIndex.pathOf(ref.uri);
    final next = offsetOf(path, ref.range.end)?.let(syntax(path).tokenFrom);
    final open = next?.type == .LT ? next?.endGroup?.next : next;
    return switch (open?.let(
      (open) => nodeAt(path, positionOf(path, open.offset)),
    )) {
      final ArgumentList list when list.leftParenthesis == open => list,
      _ => null,
    };
  }
}
