/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:ciach/src/source/dart_tokens.dart';
import 'package:ciach/src/source/declaration_tokens.dart';
import 'package:ciach/src/source/list_entries.dart';
import 'package:ciach/src/source/parameters.dart';
import 'package:ciach/src/source/patterns.dart';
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

extension ArgumentOf on Arguments {
  /// Returns the index of the argument that passes [parameter], or `null` when
  /// the call passes none.
  int? argumentOf(Parameter parameter) => parameter.isNamed
      ? named[parameter.label]
      : positional.elementAtOrNull(parameter.index);
}

extension CallArguments on SourceIndex {
  /// Returns the arguments of the call at [ref], or `null` when [ref] doesn't
  /// call what it names, as in `f(1)`, `c.m(1)` or `C.named(1)`, but tears it
  /// off, as in `list.forEach(f)`, `C.new` or `f<int>`.
  ///
  /// Also returns `null` when the syntax of the file is unknown.
  Arguments? argumentsOf(Location ref) {
    final path = SourceIndex.pathOf(ref.uri);
    final open = _argumentListAfter(ref);
    if (open == null) {
      return null;
    }
    final labels = [
      for (final argument in splitAtCommas(open.inside, areExpressions: true))
        labelOf(argument)?.lexeme,
    ];
    return (
      path: path,
      list: argumentEntriesOf(path, open),
      named: {for (final (i, label) in labels.indexed) ?label: i},
      positional: [
        for (final (i, label) in labels.indexed)
          if (label == null) i,
      ],
    );
  }

  /// Returns the `(` of the argument list that follows [ref] and its type
  /// arguments.
  Token? _argumentListAfter(Location ref) {
    if (tokenAtRef(ref) == null) {
      return null;
    }
    final path = SourceIndex.pathOf(ref.uri);
    final next = offsetOf(
      path,
      ref.range.end,
    )?.let(tokens(path).from)?.afterTypeArguments;
    return next?.lexeme == '(' && !isInPattern(next!) ? next : null;
  }
}
