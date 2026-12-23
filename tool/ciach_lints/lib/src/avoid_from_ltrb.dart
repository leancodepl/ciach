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
import 'package:analyzer/error/error.dart';
import 'package:analyzer/source/source_range.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:analyzer_plugin/utilities/fixes/fixes.dart';
import 'package:ciach_lints/src/jaspr.dart';

/// Flags a call of `Spacing.fromLTRB` from `package:jaspr`, also through the
/// `Padding` and `Margin` typedefs or a dot shorthand, which sets the sides by
/// their position, and asks for `Spacing.all`, `Spacing.symmetric` or
/// `Spacing.only`.
class AvoidFromLtrb() extends AnalysisRule {
  this : super(name: code.lowerCaseName, description: code.problemMessage);

  static const code = LintCode(
    'avoid_from_ltrb',
    "'{0}' sets the same sides without listing them by position.",
    correctionMessage: "Try replacing the call with '{0}'.",
    severity: .WARNING,
  );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    final visitor = _Visitor(this, context);
    registry
      ..addInstanceCreationExpression(this, visitor)
      ..addDotShorthandConstructorInvocation(this, visitor);
  }
}

class _Visitor(final AnalysisRule rule, final RuleContext context)
    extends SimpleAstVisitor<void> {
  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) =>
      _check(node);

  @override
  void visitDotShorthandConstructorInvocation(
    DotShorthandConstructorInvocation node,
  ) => _check(node);

  void _check(Expression node) {
    if (context.currentUnit case final unit?) {
      if (SidesRewrite.of(node, unit.content) case final rewrite?) {
        rule.reportAtNode(node, arguments: [rewrite.call]);
      }
    }
  }
}

/// Replaces the flagged `fromLTRB` call with the call that names the sides.
class NameSides({required super.context}) extends ResolvedCorrectionProducer {
  static const kind = FixKind(
    'ciach_lints.fix.nameSides',
    DartFixKindPriority.standard,
    "Replace with '{0}'",
  );

  late final _rewrite = switch (node) {
    final Expression expression => SidesRewrite.of(
      expression,
      unitResult.content,
    ),
    _ => null,
  };

  @override
  CorrectionApplicability get applicability => .automatically;

  @override
  FixKind get fixKind => kind;

  @override
  List<String> get fixArguments => [?_rewrite?.call];

  @override
  Future<void> compute(ChangeBuilder builder) async {
    if (_rewrite case final rewrite?) {
      await builder.addDartFileEdit(
        file,
        (builder) =>
            builder.addSimpleReplacement(rewrite.range, rewrite.replacement),
      );
    }
  }
}

/// The call of `all`, `symmetric` or `only` that sets the same sides as a
/// `fromLTRB` call.
///
/// `all` and `symmetric` evaluate fewer arguments than `fromLTRB`, and in
/// another order, so they are chosen only when evaluating each argument has
/// no effect. Otherwise `only` takes the four arguments in their order.
/// `only` keeps a side that is zero: given four sides, it writes the same
/// shorthand as `fromLTRB`, such as `padding: 1rem 0 0 0`, while given only
/// `top`, it writes `padding-top: 1rem`, which leaves the other sides as
/// another rule or the browser sets them.
class SidesRewrite({
  /// The range from the constructor name to the end of the arguments.
  required final SourceRange range,

  /// The code that replaces [range], such as `all(1.rem)`.
  required final String replacement,

  /// The whole call as it reads after the fix, such as `Spacing.all(1.rem)`.
  required final String call,
}) {
  /// Returns the rewrite of [node], or `null` when [node] isn't a call of
  /// `Spacing.fromLTRB`. [content] is the text of the file.
  static SidesRewrite? of(Expression node, String content) => switch (node) {
    InstanceCreationExpression(
      constructorName: ConstructorName(:final offset, :final name?),
      :final argumentList,
    ) =>
      _of(offset, name, argumentList, content),
    DotShorthandConstructorInvocation(
      :final period,
      :final constructorName,
      :final argumentList,
    ) =>
      _of(period.offset, constructorName, argumentList, content),
    _ => null,
  };

  /// Returns the rewrite of the call whose constructor is [name], written
  /// from [start] (the type name or the `.` of a dot shorthand) on.
  static SidesRewrite? _of(
    int start,
    SimpleIdentifier name,
    ArgumentList argumentList,
    String content,
  ) {
    if ((name.element, argumentList.arguments)
        case (
          ConstructorElement(
                name: 'fromLTRB',
                enclosingElement: InterfaceElement(name: 'Spacing'),
              ) &&
              final constructor,
          [
            final Expression left,
            final Expression top,
            final Expression right,
            final Expression bottom,
          ],
        )
        when isDeclaredInJaspr(constructor)) {
      String source(Expression argument) =>
          content.substring(argument.offset, argument.end);
      final unaffected = [left, top, right, bottom].every(_hasNoEffect);
      final replacement = switch (unaffected) {
        true
            when _sameValue(left, top) &&
                _sameValue(left, right) &&
                _sameValue(left, bottom) =>
          'all(${source(left)})',
        true when _sameValue(left, right) && _sameValue(top, bottom) =>
          'symmetric(vertical: ${source(top)}, horizontal: ${source(left)})',
        _ =>
          'only(left: ${source(left)}, top: ${source(top)}, right: ${source(right)}, bottom: ${source(bottom)})',
      };
      return .new(
        range: .new(name.offset, argumentList.end - name.offset),
        replacement: replacement,
        call: '${content.substring(start, name.offset)}$replacement',
      );
    }
    return null;
  }
}

/// Returns whether [a] and [b] are written the same way or are constants
/// with the same value, as `Unit.zero` and `.zero` are.
bool _sameValue(Expression a, Expression b) {
  if (a.toSource() == b.toSource()) {
    return true;
  }
  final aValue = a.computeConstantValue()?.value;
  return aValue != null && aValue == b.computeConstantValue()?.value;
}

/// Returns whether evaluating [argument] once, several times or not at all
/// makes no difference: a constant, a local variable, a parameter, or a
/// getter from `package:jaspr` on a constant, such as `1.rem`.
bool _hasNoEffect(Expression argument) =>
    _isConstant(argument) ||
    switch (argument) {
      SimpleIdentifier(
        element: LocalVariableElement() || FormalParameterElement(),
      ) =>
        true,
      PropertyAccess(
        :final target?,
        propertyName: SimpleIdentifier(element: final getter?),
      ) =>
        _isConstant(target) && isDeclaredInJaspr(getter),
      _ => false,
    };

bool _isConstant(Expression expression) =>
    expression.computeConstantValue()?.value != null;
