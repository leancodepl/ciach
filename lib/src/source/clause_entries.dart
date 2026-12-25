/// Finds types named in `with` and `implements` clauses and builds the
/// removals that delete them from those clauses.
///
/// @docImport 'package:ciach/src/settle/dead_spans.dart';
library;

import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/source/declaration_tokens.dart';
import 'package:ciach/src/source/list_cuts.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart'
    show Location, Position, Range, SymbolKind;

/// The `kind` of a [CoupledRemoval] that removes a type from a `with` or
/// `implements` clause, like `M` from `class A with M {}`. It borrows the kind
/// of a type parameter, which no other removal has, so [DeadSpans] can tell
/// these removals apart. Its `range` and `fullRange` cover the entry, like
/// `M<int>`, and its `cut` is the text that `--remove` deletes, which can hold
/// other entries too.
const clauseCutKind = SymbolKind.typeParameter;

/// A type named in a `with` or `implements` clause.
///
/// `path` is the file and `clause` the range of the clause, keyword included.
/// `name` is the position of the type's name. `keepsOne` is true for the
/// `with` clause of a mixin application class, like `class A = B with M;`,
/// which must keep at least one mixin.
typedef ClauseEntry = ({
  String path,
  Range clause,
  Position name,
  bool keepsOne,
});

extension ClauseEntries on SourceIndex {
  /// Returns the clause entry at [loc] if [loc] names an entry of a `with` or
  /// `implements` clause, like `M` in `class A with M {}` or in
  /// `class A with M<int> {}`.
  ///
  /// Returns `null` for any other reference, such as a type annotation, an
  /// `extends` or `on` clause, `p.M`, or a type argument like the `M` in
  /// `implements List<M>`.
  ClauseEntry? clauseEntryAt(Location loc) {
    final path = SourceIndex.pathOf(loc.uri);
    return switch (_clauseWith(path, loc.range.start)) {
      (:final clause, :final declaration, index: _)
          when clause.keyword.isAny(const {'with', 'implements'}) =>
        (
          path: path,
          clause: rangeBetween(
            path,
            clause.keyword.offset,
            clause.types.last.last.end,
          ),
          name: loc.range.start,
          keepsOne:
              clause.keyword.lexeme == 'with' &&
              declaration.headerEnd?.lexeme == '=',
        ),
      _ => null,
    };
  }

  /// Returns the clause in [path] with a type that starts at [name], and the
  /// index of the type in it.
  ({TypeClause clause, int index, DeclarationTokens declaration})? _clauseWith(
    String path,
    Position name,
  ) {
    final token = tokenAt(path, name);
    if (token == null || token.opener != null) {
      return null;
    }
    final declaration = declarationOf(path, token);
    for (final clause in declaration.clauses) {
      final index = clause.types.indexWhere((type) => type.first == token);
      // The `p` of `p.M` is a prefix.
      if (index != -1 && token.next?.lexeme != '.') {
        return (clause: clause, index: index, declaration: declaration);
      }
    }
    return null;
  }

  /// Returns the position of the name of each mixin after the one named at
  /// [name] in its `with` clause in [path]. There are none when [name] is in
  /// another clause.
  Iterable<Position> mixinsAfter(String path, Position name) =>
      switch (_clauseWith(path, name)) {
        (:final clause, :final index, declaration: _)
            when clause.keyword.lexeme == 'with' =>
          clause.types
              .skip(index + 1)
              .map((type) => positionOf(path, typeNameOf(type.first).offset)),
        _ => const [],
      };

  /// Returns the removal `--remove` makes for each of [entries], by entry.
  ///
  /// Each group of adjacent removed entries is cut out with the comma after it,
  /// or, for a group that ends the clause, the comma before it. When every
  /// entry goes, the whole clause goes, keyword included: `class A with M {}`
  /// becomes `class A {}`. An entry gets no removal when it would take every
  /// mixin of a mixin application class like `class A = B with M;`.
  Map<ClauseEntry, CoupledRemoval> clauseCuts(
    Iterable<ClauseEntry> entries,
    String rootPath,
  ) => {
    for (final clause in entries.groupListsBy((e) => (e.path, e.clause)).values)
      ..._cutsInClause(clause, rootPath),
  };

  /// Returns [clauseCuts] for the entries of one clause.
  ///
  /// [removed] holds the entries to remove, all from the same clause, like `C`
  /// and `D` in `with C, D, E`.
  Map<ClauseEntry, CoupledRemoval> _cutsInClause(
    List<ClauseEntry> removed,
    String rootPath,
  ) {
    final (:path, clause: _, :name, :keepsOne) = removed.first;
    final clause = _clauseWith(path, name)!.clause;
    final all = [
      for (final type in clause.types)
        rangeBetween(path, type.first.offset, type.last.end),
    ];
    final whole = _withSpaceBefore(path, clause);
    final filePath = relativePosix(path, rootPath);
    final byName = {for (final entry in removed) entry.name: entry};
    final cuts = <ClauseEntry, CoupledRemoval>{};
    for (final (:start, :end, :cut) in listCuts(
      all,
      (entry) => byName.containsKey(entry.start),
    )) {
      // A mixin application class needs at least one mixin: `class A = B;`
      // doesn't compile. So when every mixin of one would go, none does.
      if (cut == null && keepsOne) {
        continue;
      }
      final deleted = (cut ?? whole).toDeclarationRange;
      for (final entry in all.sublist(start, end)) {
        final range = entry.toDeclarationRange;
        cuts[byName[entry.start]!] = (
          filePath: filePath,
          kind: clauseCutKind,
          range: range,
          fullRange: range,
          cut: deleted,
        );
      }
    }
    return cuts;
  }

  /// Returns the range of [clause] with the whitespace before it, so that
  /// removing it leaves `class A {`, not `class A  {`.
  ///
  /// When a `//` comment ends the line before the clause, the range starts on
  /// the clause's own line instead. Otherwise the code after the clause would
  /// end up inside the comment.
  Range _withSpaceBefore(String path, TypeClause clause) {
    final comment = clause.keyword.comments.lastOrNull;
    final start = switch (comment) {
      null => clause.keyword.previous!.end,
      (:final offset, :final text) when text.startsWith('//') =>
        content(path).indexOf('\n', offset) + 1,
      (:final offset, :final text) => offset + text.length,
    };
    return rangeBetween(path, start, clause.types.last.last.end);
  }
}
