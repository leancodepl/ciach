/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:analysis_server_plugin/edit/dart/correction_producer.dart';
import 'package:analysis_server_plugin/edit/dart/dart_fix_kind_priority.dart';
import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/dart/element/type_system.dart';
import 'package:analyzer/error/error.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:analyzer_plugin/utilities/fixes/fixes.dart';
import 'package:analyzer_plugin/utilities/range_factory.dart';
import 'package:ciach_lints/src/let_extension.dart';
import 'package:ciach_lints/src/type_arguments.dart';

/// Flags the type arguments of a call, of a constructor call or of a
/// collection literal when the code around it already gives the same ones: the
/// declared return type of the function that returns it, the declared type of
/// the variable that it initializes, or the type of the parameter that it is
/// passed to. An example is `<int>[]` in `List<int> f() => <int>[];`.
class UnnecessaryTypeArgument() extends AnalysisRule {
  this : super(name: code.lowerCaseName, description: code.problemMessage);

  static const code = LintCode(
    'unnecessary_type_argument',
    "'{0}' repeats the type that the context already expects.",
    correctionMessage: "Try removing '{0}'.",
    severity: .WARNING,
  );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    registry.addTypeArgumentList(this, _Visitor(this, context.typeSystem));
  }
}

class _Visitor(final AnalysisRule rule, final TypeSystem typeSystem)
    extends SimpleAstVisitor<void> {
  @override
  void visitTypeArgumentList(TypeArgumentList node) {
    if (_contextGivesTypeArguments(node, typeSystem)) {
      rule.reportAtNode(node, arguments: [node.toSource()]);
    }
  }
}

/// Removes the type arguments that [UnnecessaryTypeArgument] flags.
class RemoveTypeArgument({required super.context})
    extends ResolvedCorrectionProducer {
  static const kind = FixKind(
    'ciach_lints.fix.removeTypeArgument',
    DartFixKindPriority.standard,
    "Remove '{0}'",
  );

  @override
  CorrectionApplicability get applicability => .automatically;

  @override
  FixKind get fixKind => kind;

  @override
  List<String> get fixArguments => [getRangeText(range.node(node))];

  @override
  Future<void> compute(ChangeBuilder builder) async {
    if (node case final TypeArgumentList node
        when _contextGivesTypeArguments(node, typeSystem)) {
      await builder.addDartFileEdit(
        file,
        (builder) => builder.addDeletion(range.node(node)),
      );
    }
  }
}

/// Whether the call, the constructor call or the collection literal that
/// [node] belongs to infers the same type arguments from its context without
/// [node].
bool _contextGivesTypeArguments(TypeArgumentList node, TypeSystem typeSystem) {
  final expression = switch (node.parent) {
    NamedType(
      parent: ConstructorName(parent: final InstanceCreationExpression call),
    ) =>
      call,
    final Expression expression => expression,
    _ => null,
  };
  if (expression == null) {
    return false;
  }
  final context = _contextType(expression);
  // A `dynamic` context expects nothing, so it gives no type argument.
  if (context == null || context is DynamicType) {
    return false;
  }
  bool isExpected(DartType? type) =>
      type == context || type == typeSystem.promoteToNonNull(context);

  return switch (expression) {
    TypedLiteral(:final staticType) ||
    InstanceCreationExpression(:final staticType) => isExpected(staticType),
    InvocationExpression(
      function: Expression(
        staticType: FunctionType(:final typeParameters, :final returnType),
      ),
      staticInvokeType: FunctionType(returnType: final type),
    )
        when !_namesElementType(expression) =>
      switch (returnType) {
        // For `T f<T>()`, a context of `int?` gives `int?`, not `int`. The
        // body of `let` doesn't use its type argument, so there only the type
        // of the call changes.
        TypeParameterType(nullabilitySuffix: .none) =>
          typeParameters.length == 1 &&
              (type == context ||
                  expression is MethodInvocation &&
                      callsLet(expression) &&
                      isExpected(type) &&
                      !_promotesVariable(expression, context)),
        // For `T? f<T>()`, a context of `int?` gives `int`, not `int?`.
        _ =>
          isExpected(type) &&
              node.arguments.every(
                (argument) => switch (argument.type) {
                  final type? => typeSystem.isNonNullable(type),
                  null => false,
                },
              ) &&
              typeParameters.every(
                (parameter) => _mentions(returnType, parameter),
              ),
      },
    _ => false,
  };
}

/// Whether [node] initializes a local variable of the type [declared] that
/// Dart then treats as a variable of the type of [node], which isn't
/// [declared].
///
/// After `int? x = 1;`, `x.isEven` compiles, because `1` is an `int`. Dart
/// doesn't do that for a `final` variable with a declared type.
bool _promotesVariable(Expression node, DartType declared) =>
    switch (node.parent) {
      VariableDeclaration(
        declaredFragment: Fragment(
          element: LocalVariableElement(isFinal: false),
        ),
      ) =>
        node.staticType != declared,
      _ => false,
    };

/// Whether [node] calls `whereType` or `cast` from the SDK, whose type
/// argument says what the call does.
bool _namesElementType(InvocationExpression node) => switch (node) {
  MethodInvocation(
    methodName: SimpleIdentifier(
      name: 'whereType' || 'cast',
      element: Element(library: LibraryElement(isInSdk: true)),
    ),
  ) =>
    true,
  _ => false,
};

/// Whether [type] is [parameter] or has it as a type argument, as in
/// `List<T>` and `Map<String, List<T>>`.
bool _mentions(DartType type, TypeParameterElement parameter) => switch (type) {
  TypeParameterType(:final element) => element == parameter,
  InterfaceType(:final typeArguments) => typeArguments.any(
    (argument) => _mentions(argument, parameter),
  ),
  _ => false,
};

/// The type that the code around [node] expects from it, when [node] is all
/// of a returned expression, of a variable's initializer or of an argument,
/// and that type is written in the code; `null` otherwise.
///
/// An `async` function or a generator expects another type than the one it
/// declares, and the parameter type of a call that infers type arguments
/// depends on the argument, so they give no type.
DartType? _contextType(Expression node) => switch (node.parent) {
  ExpressionFunctionBody(
    isAsynchronous: false,
    isGenerator: false,
    :final parent,
  ) =>
    _declaredReturnType(parent),
  ReturnStatement() => switch (node.thisOrAncestorOfType<FunctionBody>()) {
    FunctionBody(isAsynchronous: false, isGenerator: false, :final parent) =>
      _declaredReturnType(parent),
    _ => null,
  },
  VariableDeclaration(
    parent: VariableDeclarationList(type: TypeAnnotation(:final type)),
  ) =>
    type,
  ArgumentList(:final parent) when !infersTypeArguments(parent) =>
    node.correspondingParameter?.type,
  NamedArgument(
    parent: ArgumentList(:final parent),
    :final correspondingParameter,
  )
      when !infersTypeArguments(parent) =>
    correspondingParameter?.type,
  _ => null,
};

/// The return type that the function with the body that is a child of
/// [function] declares, or `null` for a function without one, such as a
/// closure.
DartType? _declaredReturnType(AstNode? function) => switch (function) {
  FunctionExpression(
    parent: FunctionDeclaration(returnType: TypeAnnotation(:final type)),
  ) ||
  MethodDeclaration(returnType: TypeAnnotation(:final type)) => type,
  _ => null,
};
