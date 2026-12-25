/// Works out the text `--remove` deletes for a field or top-level variable.
///
/// One statement can declare several variables, like `int a = 1, b = 2;`.
/// Removing some of them cuts each out with a comma; removing all of them
/// deletes the whole statement.
library;

import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/source/dart_tokens.dart';
import 'package:ciach/src/source/declaration_tokens.dart';
import 'package:ciach/src/source/list_cuts.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Position;

/// A field or top-level variable, identified by its file and the position of
/// its name.
typedef DeclaratorAt = ({String path, Position name});

extension DeclaratorCuts on SourceIndex {
  /// Returns the range `--remove` deletes for each of [declarators], except
  /// those whose syntax is unknown.
  ///
  /// When every variable a statement declares is in [declarators], the range
  /// is the whole statement, with its doc comment, annotations and `;`.
  /// Otherwise each group of adjacent removed variables is cut out with the
  /// comma after it, or, for a group that ends the statement, the comma before
  /// it.
  Map<DeclaratorAt, DeclarationRange> declaratorCuts(
    Iterable<DeclaratorAt> declarators,
  ) {
    final removed = {
      for (final declarator in declarators)
        ?tokenAt(declarator.path, declarator.name): declarator,
    };
    return {
      for (final MapEntry(key: statement, value: names)
          in removed.keys
              .groupListsBy((name) => declarationOf(removed[name]!.path, name))
              .entries)
        ..._cutsInStatement(removed[names.first]!.path, statement, removed),
    };
  }

  /// Returns [declaratorCuts] for the variables of [statement], such as
  /// `int a = 1, b = 2`, that are in [removed].
  Map<DeclaratorAt, DeclarationRange> _cutsInStatement(
    String path,
    DeclarationTokens statement,
    Map<Token, DeclaratorAt> removed,
  ) {
    final declaratorIn = {
      for (final (:name, :end) in statement.variables)
        rangeBetween(path, name.offset, end): removed[name],
    };
    final siblings = declaratorIn.keys.toList();
    return {
      for (final (:start, :end, :cut) in listCuts(
        siblings,
        (sibling) => declaratorIn[sibling] != null,
      ))
        for (final sibling in siblings.sublist(start, end))
          // When every variable goes, the whole statement goes.
          declaratorIn[sibling]!:
              (cut ??
                      rangeBetween(
                        path,
                        statement.range.first.offsetWithDocComment,
                        statement.range.last.end,
                      ))
                  .toDeclarationRange,
    };
  }
}
