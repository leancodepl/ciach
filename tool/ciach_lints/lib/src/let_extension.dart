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

/// Returns the function that [body] calls with one argument, its tear-off,
/// and that argument: `int.parse` and `v` for `int.parse(v)`, or `null` for
/// any other [body].
({Element? function, String tearOff, Expression argument})? tearOffIn(
  Expression body,
) => switch (body) {
  MethodInvocation(
    typeArguments: null,
    isCascaded: false,
    argumentList: ArgumentList(arguments: [final Expression argument]),
    target: (null ||
            Identifier(element: InterfaceElement() || PrefixElement())) &&
        final target,
    :final methodName,
  ) =>
    (
      function: methodName.element,
      tearOff: [?target?.toSource(), methodName.name].join('.'),
      argument: argument,
    ),
  _ => null,
};
