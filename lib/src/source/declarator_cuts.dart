/// Works out the text `--remove` deletes for a field or top-level variable.
///
/// One statement can declare several variables, like `int a = 1, b = 2;`.
/// Removing some of them cuts each out with a comma; removing all of them
/// deletes the whole statement.
library;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:ciach/src/model/unused_declaration.dart';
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
        if (nodeAt(declarator.path, declarator.name)
            case final VariableDeclaration variable)
          variable: declarator,
    };
    return {
      for (final MapEntry(key: list, value: variables)
          in removed.keys.groupListsBy((variable) => variable.parent!).entries)
        ..._cutsInStatement(
          removed[variables.first]!.path,
          list as VariableDeclarationList,
          removed,
        ),
    };
  }

  /// Returns [declaratorCuts] for the variables of [list], such as
  /// `int a = 1, b = 2`, that are in [removed].
  Map<DeclaratorAt, DeclarationRange> _cutsInStatement(
    String path,
    VariableDeclarationList list,
    Map<VariableDeclaration, DeclaratorAt> removed,
  ) {
    final declaratorIn = {
      for (final variable in list.variables)
        rangeOf(path, variable): removed[variable],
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
              (cut ?? rangeOf(path, list.parent!)).toDeclarationRange,
    };
  }
}
