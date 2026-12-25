/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

/// The code that uses a constructor without calling it by the name of its
/// class.
library;

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:ciach/src/source/dart_syntax.dart';

/// A mixin application class, such as `class Mix = Base with M;`, or a type
/// alias, which its superclass can be: its name, and the name of the superclass
/// or of the aliased type.
typedef ClassAlias = ({Token name, bool isClass, Token superclass});

extension ConstructorSyntax on CompilationUnit {
  /// The mixin application classes and the aliases of named types.
  Iterable<ClassAlias> get classAliases => [
    for (final declaration in declarations)
      ?switch (declaration) {
        ClassTypeAlias(:final name, :final superclass) => (
          name: name,
          isClass: true,
          superclass: superclass.name,
        ),
        GenericTypeAlias(
          :final name,
          type: NamedType(name: final superclass),
        ) =>
          (name: name, isClass: false, superclass: superclass),
        _ => null,
      },
  ];

  /// The names of the superclass constructors that constructors call, such as
  /// `named` in `Sub() : super.named();`.
  Iterable<Token> get superConstructorNames => _constructors.superCalls
      .map((call) => call.constructorName?.token)
      .nonNulls;

  /// The names in the target of each redirecting factory, such as `Circle` and
  /// `named` in `factory Shape() = Circle.named;`.
  Iterable<List<Token>> get redirectionTargets => _constructors.targets.map(
    (target) => tokensBetween(
      target.offset,
      target.end,
    ).where((token) => token.isIdentifier).toList(),
  );

  /// Whether the type named at [offset] is followed by the name of a
  /// constructor, as in `Mix.named` and `Mix<int>.named`.
  bool isConstructorNameAfter(int offset) {
    final next = tokenAt(offset)?.next;
    final afterType = next?.type == .LT ? next?.endGroup?.next : next;
    return afterType?.type == .PERIOD;
  }

  _Constructors get _constructors {
    final constructors = _Constructors();
    accept(constructors);
    return constructors;
  }
}

/// Collects what constructors call in place of a body or before it.
final class _Constructors extends RecursiveAstVisitor<void> {
  final superCalls = <SuperConstructorInvocation>[];
  final targets = <ConstructorName>[];

  @override
  void visitSuperConstructorInvocation(SuperConstructorInvocation node) =>
      superCalls.add(node);

  @override
  void visitConstructorDeclaration(ConstructorDeclaration node) {
    if (node.redirectedConstructor case final target?) {
      targets.add(target);
    }
    super.visitConstructorDeclaration(node);
  }

  // No constructor is declared in the body of a function.
  @override
  void visitBlockFunctionBody(BlockFunctionBody node) {}
}
