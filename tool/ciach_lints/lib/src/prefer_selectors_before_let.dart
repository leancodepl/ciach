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
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type_system.dart';
import 'package:analyzer/error/error.dart';
import 'package:analyzer/source/source_range.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:analyzer_plugin/utilities/fixes/fixes.dart';
import 'package:analyzer_plugin/utilities/range_factory.dart';
import 'package:ciach_lints/src/let_extension.dart';
import 'package:ciach_lints/src/names.dart';
import 'package:collection/collection.dart';

/// Flags `x?.let((v) => f(v.y))`, whose function starts by applying
/// selectors to its parameter, and asks for `x?.y.let(f)`, or for `x?.y`
/// when the function only applies selectors.
class PreferSelectorsBeforeLet() extends AnalysisRule {
  this : super(name: code.lowerCaseName, description: code.problemMessage);

  static const code = LintCode(
    'prefer_selectors_before_let',
    "The function passed to 'let' starts by applying '{0}' to its parameter, which the chain before the 'let' can do.",
    correctionMessage: "Try replacing the 'let' with '{1}'.",
    severity: .WARNING,
  );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    registry.addMethodInvocation(this, _Visitor(this, context));
  }
}

class _Visitor(final AnalysisRule rule, final RuleContext context)
    extends SimpleAstVisitor<void> {
  @override
  void visitMethodInvocation(MethodInvocation node) {
    final content = context.currentUnit?.content;
    if (content == null) {
      return;
    }
    if (LetSelectors.of(node, context.typeSystem) case final selectors?) {
      String textOf(SourceRange range) =>
          content.substring(range.offset, range.end);
      rule.reportAtNode(
        node,
        arguments: [
          textOf(selectors.selectorRange),
          selectors.rewrite(textOf, sketch: true),
        ],
      );
    }
  }
}

/// Moves the selectors that a `let` function starts with into the chain
/// before the `let`.
class MoveSelectorsBeforeLet({required super.context})
    extends ResolvedCorrectionProducer {
  static const kind = FixKind(
    'ciach_lints.fix.moveSelectorsBeforeLet',
    DartFixKindPriority.standard,
    "Replace with '{0}'",
  );

  late final _selectors = switch (node) {
    final MethodInvocation node => LetSelectors.of(node, typeSystem),
    _ => null,
  };

  String _textOf(SourceRange range) => getRangeText(range);

  @override
  CorrectionApplicability get applicability => .automatically;

  @override
  FixKind get fixKind => kind;

  @override
  List<String> get fixArguments => [
    ?_selectors?.rewrite(_textOf, sketch: true),
  ];

  @override
  Future<void> compute(ChangeBuilder builder) async {
    if (_selectors case final selectors?) {
      await builder.addDartFileEdit(
        file,
        (builder) => builder.addSimpleReplacement(
          range.node(selectors.invocation),
          selectors.rewrite(_textOf, sketch: false),
        ),
      );
    }
  }
}

/// A call `x?.let((v) => body)` or `x.let((v) => body)`, the [invocation],
/// whose function reads its [parameter] once, at [use], and applies the
/// selectors of [chain] to it. [chain] is all of [body], or [body] evaluates
/// it before anything else, so moving it before the `let` keeps the order of
/// evaluation.
class LetSelectors._({
  required final MethodInvocation invocation,
  required final String parameter,
  required final Expression body,
  required final SimpleIdentifier use,
  required final Expression chain,
}) {
  /// The selectors that the function of [invocation] can leave to the
  /// chain before it, or `null` when there are none.
  static LetSelectors? of(MethodInvocation invocation, TypeSystem typeSystem) {
    if (invocation
        case MethodInvocation(
          target: _?,
          isCascaded: false,
          typeArguments: null,
          argumentList: ArgumentList(
            arguments: [
              FunctionExpression(
                typeParameters: null,
                parameters: FormalParameterList(
                  parameters: [
                    FormalParameter(
                      isExplicitlyTyped: false,
                      isRequiredPositional: true,
                      functionTypedSuffix: null,
                      :final name?,
                      declaredFragment: FormalParameterFragment(:final element),
                    ),
                  ],
                ),
                body: ExpressionFunctionBody(
                  isAsynchronous: false,
                  isGenerator: false,
                  expression: final body,
                ),
              ),
            ],
          ),
        )
        when callsLet(invocation)) {
      final uses = _Uses(element);
      body.accept(uses);
      if (uses.found case [final use]) {
        final chain = _movableChain(use, body, typeSystem);
        if (chain != null) {
          return ._(
            invocation: invocation,
            parameter: name.lexeme,
            body: body,
            use: use,
            chain: chain,
          );
        }
      }
    }
    return null;
  }

  /// The range of the selectors that [chain] applies to [use], as `.y.z`
  /// in `v.y.z`.
  SourceRange get selectorRange => range.endEnd(use, chain);

  /// The code that replaces [invocation], with [textOf] giving the source of
  /// a range: `x?.y` when [chain] is the whole [body], `x?.y.let(f)` when
  /// [body] then calls a function `f` on it, and `x?.y.let((y) => …)`
  /// otherwise. With [sketch], the function body is elided.
  String rewrite(
    String Function(SourceRange range) textOf, {
    required bool sketch,
  }) {
    final receiver = invocation.target!;
    final nullAware = invocation.operator?.type == .QUESTION_PERIOD ? '?' : '';
    final head =
        '${textOf(range.node(receiver))}$nullAware${textOf(selectorRange)}';
    if (chain == body) {
      return head;
    }
    if (_tearOff(textOf) case final function?) {
      return '$head.let($function)';
    }
    final name = _newParameterName;
    if (sketch) {
      return '$head.let(($name) => …)';
    }
    final replaced = _bracedInterpolation(textOf) ?? chain;
    final newBody =
        '${textOf(range.startStart(body, replaced))}${replaced == chain ? name : '\$$name'}${textOf(range.endEnd(replaced, body))}';
    return '$head.let(($name) => $newBody)';
  }

  /// The interpolation `${v.y}` when [chain] is all of it and the string
  /// doesn't go on with a letter, digit or `_`, so that `$y` can replace it.
  InterpolationExpression? _bracedInterpolation(
    String Function(SourceRange range) textOf,
  ) => switch (chain.parent) {
    final InterpolationExpression interpolation
        when !_identifierPart.hasMatch(
          textOf(SourceRange(interpolation.end, 1)),
        ) =>
      interpolation,
    _ => null,
  };

  static final _identifierPart = RegExp(r'[\w$]');

  /// The name of the new parameter, which holds the value of [chain]: the
  /// last name in [chain] without its leading underscores, as `name` for
  /// `v._name` and `items` for `v.items[0]`, or [parameter] when [body]
  /// already uses that name.
  String get _newParameterName {
    final lastName = _lastName(chain);
    final name = lastName == null ? null : withoutLeadingUnderscores(lastName);
    if (name == null) {
      return parameter;
    }
    final references = _References(name, skip: chain);
    body.accept(references);
    return references.found ? parameter : name;
  }

  /// The function that [body] calls with the value of [chain] as its only
  /// argument, as a tear-off: `f` for `f(v.y)` and `int.parse` for
  /// `int.parse(v.y)`; `null` for any other [body].
  String? _tearOff(String Function(SourceRange range) textOf) => switch (body) {
    MethodInvocation(
      typeArguments: null,
      isCascaded: false,
      argumentList: ArgumentList(arguments: [final argument]),
      :final target,
      :final methodName,
    )
        when argument == chain && _isPlainFunction(methodName.element) =>
      switch (target) {
        null => methodName.name,
        Identifier(element: InterfaceElement() || PrefixElement()) =>
          '${textOf(range.node(target))}.${methodName.name}',
        _ => null,
      },
    _ => null,
  };

  /// Whether [element] can be torn off without inferring type arguments: a
  /// function or method that has no type parameters.
  static bool _isPlainFunction(Element? element) => switch (element) {
    ExecutableElement(typeParameters: []) => element is! GetterElement,
    _ => false,
  };

  static String? _lastName(Expression node) => switch (node) {
    PrefixedIdentifier(:final identifier) => identifier.name,
    PropertyAccess(:final propertyName) => propertyName.name,
    MethodInvocation(:final methodName) => methodName.name,
    IndexExpression(:final target?) => _lastName(target),
    PostfixExpression(:final operand) => _lastName(operand),
    _ => null,
  };
}

/// The longest chain of selectors from [use] that can move before the `let`
/// whose function has [body], or `null` when there is none.
///
/// The chain is either all of [body], or ends at a value that can't be
/// `null`, so that `let` can follow it without `?.`. A chain that doesn't
/// cover [body] has to be evaluated before anything else in it, and can't
/// contain `?.`, which would skip the rest of [body] where the function
/// doesn't.
Expression? _movableChain(
  SimpleIdentifier use,
  Expression body,
  TypeSystem typeSystem,
) {
  final steps = [..._steps(use)];
  if (steps.isEmpty ||
      steps.first is PostfixExpression ||
      _isNullAware(steps.first)) {
    return null;
  }
  if (steps.last == body) {
    return body;
  }
  final plain = steps.takeWhile((step) => !_isNullAware(step));
  final chain = plain.lastWhereOrNull(
    (step) => switch (step.staticType) {
      final type? => typeSystem.isNonNullable(type),
      null => false,
    },
  );
  return chain != null && _isEvaluatedFirst(chain, body) ? chain : null;
}

/// The expressions that each apply one more selector to [use]: `v.y`, then
/// `v.y.z`, for `v.y.z`. The selectors are reads of getters, calls of
/// methods that have no type parameters to infer, index operators and `!`;
/// a tear-off of a generic method or a call of one is inferred from where
/// it is, which changes when it moves.
Iterable<Expression> _steps(SimpleIdentifier use) sync* {
  Expression node = use;
  while (true) {
    final next = switch (node.parent) {
      final PrefixedIdentifier parent
          when parent.prefix == node &&
              parent.identifier.element is GetterElement =>
        parent,
      final PropertyAccess parent
          when parent.target == node &&
              !parent.isCascaded &&
              parent.propertyName.element is GetterElement =>
        parent,
      final MethodInvocation parent
          when parent.target == node &&
              !parent.isCascaded &&
              _hasNoInferredTypes(parent) =>
        parent,
      final IndexExpression parent
          when parent.target == node && !parent.isCascaded =>
        parent,
      final PostfixExpression parent
          when parent.operand == node && parent.operator.type == .BANG =>
        parent,
      _ => null,
    };
    if (next == null || _isWritten(next)) {
      return;
    }
    yield next;
    node = next;
  }
}

bool _hasNoInferredTypes(MethodInvocation node) =>
    switch (node.methodName.element) {
      MethodElement(typeParameters: []) => true,
      MethodElement() => node.typeArguments != null,
      _ => false,
    };

/// Whether [node] is assigned or incremented, as `v.y` is in `v.y = 1` and
/// `v.y++`, so that its value can't move into a variable.
bool _isWritten(Expression node) => switch (node.parent) {
  AssignmentExpression(:final leftHandSide) => leftHandSide == node,
  PrefixExpression(:final operator) ||
  PostfixExpression(:final operator) => operator.type.isIncrementOperator,
  _ => false,
};

bool _isNullAware(Expression step) => switch (step) {
  PropertyAccess(:final operator) ||
  MethodInvocation(:final operator?) => operator.type == .QUESTION_PERIOD,
  IndexExpression(:final question) => question != null,
  _ => false,
};

/// Whether [body] evaluates [node] before anything else and always, as in
/// `f(v.y, g())`, `v.y + 1` and `'${v.y}'`, but not in `g() + v.y` or
/// `c ? v.y : 0`. Each enclosing expression up to [body] has to evaluate the
/// one before it first; a call evaluates its first argument first only when
/// finding the function has no effects, as for `f(…)` and `Class.f(…)`.
bool _isEvaluatedFirst(Expression node, Expression body) {
  for (AstNode child = node; child != body;) {
    final parent = child.parent!;
    final first = switch (parent) {
      // The argument list case below checks the call.
      _ when child is ArgumentList => true,
      ParenthesizedExpression() ||
      AsExpression() ||
      IsExpression() ||
      NamedArgument() ||
      RecordLiteralNamedField() ||
      InterpolationExpression() => true,
      PrefixExpression(:final operator) => !operator.type.isIncrementOperator,
      PostfixExpression(:final operator) => operator.type == .BANG,
      PropertyAccess(:final target) ||
      MethodInvocation(:final target) ||
      IndexExpression(:final target) => target == child,
      BinaryExpression(:final leftOperand) => leftOperand == child,
      ConditionalExpression(:final condition) => condition == child,
      ArgumentList(:final arguments) =>
        arguments.first == child && _findsCalleeWithoutEffects(parent.parent),
      RecordLiteral(:final fields) => fields.first == child,
      ListLiteral(:final elements) ||
      SetOrMapLiteral(:final elements) => elements.first == child,
      MapLiteralEntry(:final key) => key == child,
      StringInterpolation(:final elements) =>
        elements.whereType<InterpolationExpression>().first == child,
      _ => false,
    };
    if (!first) {
      return false;
    }
    child = parent;
  }
  return true;
}

/// Whether finding the function that [call] calls has no effects, so that
/// the call evaluates its arguments before anything else: a call of a
/// function or a method of `this` by its name, a static method, or a
/// constructor.
bool _findsCalleeWithoutEffects(AstNode? call) => switch (call) {
  MethodInvocation(
    target: null,
    methodName: SimpleIdentifier(:final element),
  ) =>
    element is ExecutableElement && element is! GetterElement,
  MethodInvocation(
    target: ThisExpression() ||
        Identifier(
          element: InterfaceElement() || PrefixElement() || ExtensionElement(),
        ),
  ) ||
  InstanceCreationExpression() ||
  DotShorthandConstructorInvocation() ||
  DotShorthandInvocation() => true,
  _ => false,
};

/// Collects the identifiers that read a parameter, the [element].
class _Uses(final Element element) extends RecursiveAstVisitor<void> {
  final found = <SimpleIdentifier>[];

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (node.element == element) {
      found.add(node);
    }
  }
}

/// Finds whether a node refers to a [name] outside [skip], which a new
/// variable of that name would hide. A name after `.` or before `:` in an
/// argument refers to a member or a parameter, which the variable doesn't
/// hide.
class _References(final String name, {required final AstNode skip})
    extends GeneralizingAstVisitor<void> {
  bool found = false;

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    final isMemberName = switch (node.parent) {
      PrefixedIdentifier(:final identifier) => identifier == node,
      PropertyAccess(:final propertyName) => propertyName == node,
      MethodInvocation(target: _?, :final methodName) => methodName == node,
      Label() => true,
      _ => false,
    };
    if (node.name == name && !isMemberName) {
      found = true;
    }
  }

  @override
  void visitNamedType(NamedType node) {
    if (node.importPrefix == null && node.name.lexeme == name) {
      found = true;
    }
    super.visitNamedType(node);
  }

  @override
  void visitNode(AstNode node) {
    if (node != skip) {
      super.visitNode(node);
    }
  }
}
