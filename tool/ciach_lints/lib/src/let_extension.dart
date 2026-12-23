/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';

/// Whether [node] calls `let` from the `Let` extension in
/// `package:ciach/src/util/extensions.dart`, not another method of that name.
bool callsLet(MethodInvocation node) => switch (node.methodName.element) {
  MethodElement(
    name: 'let',
    enclosingElement: ExtensionElement(name: 'Let', :final library),
  ) =>
    library.uri == letLibrary,
  _ => false,
};

/// The library that declares `let`.
final letLibrary = Uri.parse('package:ciach/src/util/extensions.dart');
