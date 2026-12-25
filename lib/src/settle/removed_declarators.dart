/*
 * AI-Provenance:
 *   harness: Claude Code
 */

import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/source/declarator_cuts.dart';
import 'package:ciach/src/util/paths.dart';

extension FindingDeclarators on UnusedDeclaration {
  /// The fields and top-level variables that the removal of this finding
  /// deletes.
  List<DeclaratorAt> declarators(String rootPath) => [
    if (declaratorKinds.contains(kind)) declaratorAt(rootPath),
    for (final coupled in coupledRemovals)
      if (declaratorKinds.contains(coupled.kind))
        coupled.declaratorAt(rootPath),
  ];

  /// This field or top-level variable.
  DeclaratorAt declaratorAt(String rootPath) => (
    path: absoluteUnder(filePath, rootPath),
    name: .new(line: line - 1, character: column - 1),
  );
}

extension CoupledDeclarator on CoupledRemoval {
  /// This field, whose range starts at its name.
  DeclaratorAt declaratorAt(String rootPath) => (
    path: absoluteUnder(filePath, rootPath),
    name: .new(line: range.startLine, character: range.startColumn),
  );
}
