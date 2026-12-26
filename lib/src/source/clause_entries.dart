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

/// A type named in a `with` or `implements` clause, by its file and the
/// position of its name.
typedef ClauseEntry = ({String path, Position name});

extension ClauseEntries on SourceIndex {
  /// Returns the clause entry at [loc] if [loc] names an entry of a `with` or
  /// `implements` clause, like `M` in `class A with M {}` or in
  /// `class A with M<int> {}`.
  ///
  /// Returns `null` for any other reference, such as a type annotation, an
  /// `extends` or `on` clause, `p.M`, or a type argument like the `M` in
  /// `implements List<M>`.
  ClauseEntry? clauseEntryAt(Location loc) {
    final entry = (path: SourceIndex.pathOf(loc.uri), name: loc.range.start);
    final keyword = _clauseWith(entry)?.clause.keyword;
    return keyword?.isAny(const {'with', 'implements'}) ?? false ? entry : null;
  }

  /// Returns the clause with a type that starts at [entry], and the index of
  /// the type in it.
  ({TypeClause clause, int index, DeclarationTokens declaration})? _clauseWith(
    ClauseEntry entry,
  ) {
    final token = tokenAt(entry.path, entry.name);
    if (token == null || token.opener != null) {
      return null;
    }
    final declaration = declarationOf(entry.path, token);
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
      switch (_clauseWith((path: path, name: name))) {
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
    for (final clause
        in entries.groupListsBy((e) => _clauseWith(e)!.clause.keyword).values)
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
    final path = removed.first.path;
    final (:clause, :declaration, index: _) = _clauseWith(removed.first)!;
    final keepsOne =
        clause.keyword.lexeme == 'with' && declaration.headerEnd?.lexeme == '=';
    final whole = _withSpaceBefore(path, clause);
    final filePath = relativePosix(path, rootPath);
    final byName = {
      for (final entry in removed) tokenAt(path, entry.name): entry,
    };
    Range rangeOf(TokenRange type) =>
        rangeBetween(path, type.first.offset, type.last.end);
    return {
      for (final (removed: types, :cut) in listCuts(
        clause.types,
        rangeOf: rangeOf,
        isRemoved: (type) => byName.containsKey(type.first),
      ))
        // A mixin application class needs at least one mixin: `class A = B;`
        // doesn't compile. So when every mixin of one would go, none does.
        if (cut != null || !keepsOne)
          for (final type in types)
            byName[type.first]!: (
              filePath: filePath,
              kind: clauseCutKind,
              range: rangeOf(type).toDeclarationRange,
              fullRange: rangeOf(type).toDeclarationRange,
              cut: (cut ?? whole).toDeclarationRange,
            ),
    };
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
