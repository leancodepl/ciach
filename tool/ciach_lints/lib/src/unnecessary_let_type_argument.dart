/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:analysis_server_plugin/edit/dart/correction_producer.dart';
import 'package:analysis_server_plugin/edit/dart/dart_fix_kind_priority.dart';
import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/dart/element/type_system.dart';
import 'package:analyzer/error/error.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:analyzer_plugin/utilities/fixes/fixes.dart';
import 'package:analyzer_plugin/utilities/range_factory.dart';
import 'package:ciach_lints/src/let_extension.dart';

/// Flags the type argument of `x?.let<T>((v) => .new(…))`, whose function
/// returns a dot shorthand, when the code around the `let` already expects
/// a `T` or a `T?`: the declared return type of the function that returns
/// it, the declared type of the variable that it initializes, or the type of
/// the parameter that it is passed to. That context gives the shorthand the
/// same type without the type argument.
class UnnecessaryLetTypeArgument() extends AnalysisRule {
  this : super(name: code.lowerCaseName, description: code.problemMessage);

  static const code = LintCode(
    'unnecessary_let_type_argument',
    "The type argument '{0}' repeats the type that the context gives this 'let'.",
    correctionMessage: "Try removing '<{0}>'.",
    severity: .WARNING,
  );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    registry.addMethodInvocation(this, _Visitor(this, context.typeSystem));
  }
}

class _Visitor(final AnalysisRule rule, final TypeSystem typeSystem)
    extends SimpleAstVisitor<void> {
  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (unnecessaryLetTypeArgument(node, typeSystem) case final argument?) {
      rule.reportAtNode(
        argument,
        arguments: [argument.arguments.single.toSource()],
      );
    }
  }
}

/// Removes the type argument of a `let`.
class RemoveLetTypeArgument({required super.context})
    extends ResolvedCorrectionProducer {
  static const kind = FixKind(
    'ciach_lints.fix.removeLetTypeArgument',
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
    if (node case TypeArgumentList(parent: final MethodInvocation invocation)
        when unnecessaryLetTypeArgument(invocation, typeSystem) == node) {
      await builder.addDartFileEdit(
        file,
        (builder) => builder.addDeletion(range.node(node)),
      );
    }
  }
}

/// The type argument list of [node] when [node] is a `let` whose function
/// returns a dot shorthand and whose context expects the type that the list
/// names, or that type made nullable; otherwise `null`.
TypeArgumentList? unnecessaryLetTypeArgument(
  MethodInvocation node,
  TypeSystem typeSystem,
) {
  if (node
      case MethodInvocation(
        :final typeArguments?,
        argumentList: ArgumentList(
          arguments: [
            FunctionExpression(
              body: ExpressionFunctionBody(
                expression: DotShorthandConstructorInvocation() ||
                    DotShorthandInvocation() ||
                    DotShorthandPropertyAccess(),
              ),
            ),
          ],
        ),
      )
      when callsLet(node)) {
    final typeArgument = typeArguments.arguments.single.type;
    final context = _contextType(node);
    if (typeArgument != null &&
        context != null &&
        (context == typeArgument ||
            typeSystem.isNullable(context) &&
                typeSystem.promoteToNonNull(context) == typeArgument)) {
      return typeArguments;
    }
  }
  return null;
}

/// The type that the code around [node] expects from it, when [node] is all
/// of a returned expression, of a variable's initializer or of an argument,
/// and that type is written in the code; `null` otherwise.
///
/// An `async` function or a generator expects another type than the one it
/// declares, and the parameter type of a call that infers type arguments
/// depends on the argument, so they give no type.
DartType? _contextType(MethodInvocation node) => switch (node.parent) {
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
  ArgumentList(:final parent) when !_infersTypeArguments(parent) =>
    node.correspondingParameter?.type,
  NamedArgument(
    parent: ArgumentList(:final parent),
    :final correspondingParameter,
  )
      when !_infersTypeArguments(parent) =>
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

/// Whether [call] infers type arguments, as `f(x)` does for
/// `T f<T>(T value)` and `Box(x)` does for a generic class `Box`.
bool _infersTypeArguments(AstNode? call) => switch (call) {
  InvocationExpression(typeArguments: null, :final typeArgumentTypes?) =>
    typeArgumentTypes.isNotEmpty,
  InstanceCreationExpression(
    constructorName: ConstructorName(type: NamedType(typeArguments: null)),
    staticType: InterfaceType(:final typeArguments),
  ) =>
    typeArguments.isNotEmpty,
  InvocationExpression() ||
  InstanceCreationExpression() ||
  SuperConstructorInvocation() ||
  RedirectingConstructorInvocation() => false,
  _ => true,
};
