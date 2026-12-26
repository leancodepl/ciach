/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:analysis_server_plugin/edit/dart/dart_fix_kind_priority.dart';
import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/error/error.dart';
import 'package:analyzer_plugin/utilities/fixes/fixes.dart';
import 'package:analyzer_plugin/utilities/range_factory.dart';
import 'package:ciach_lints/src/library_of.dart';
import 'package:ciach_lints/src/replacement_fix.dart';
import 'package:ciach_lints/src/source_text.dart';

/// Flags `(s ?? '').isEmpty`, `(s ?? '').isNotEmpty` and `(s ?? '').length`,
/// which fall back to an empty string only to read it. The lint asks for
/// `s?.isEmpty ?? true`, `s?.isNotEmpty ?? false` and `s?.length ?? 0`.
/// `avoid_empty_collection_fallback` flags the same reads from an empty
/// collection, and [MoveFallbackToChainEnd] fixes both.
class AvoidEmptyStringFallback() extends AnalysisRule {
  this : super(name: code.lowerCaseName, description: code.problemMessage);

  static const code = LintCode(
    'avoid_empty_string_fallback',
    "This '??' falls back to an empty string only to read '{0}' from it.",
    correctionMessage: "Try replacing it with '{1}'.",
    severity: .WARNING,
  );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    registry.addPropertyAccess(this, _Visitor(this));
  }
}

class _Visitor(final AnalysisRule rule) extends SimpleAstVisitor<void> {
  @override
  void visitPropertyAccess(PropertyAccess node) {
    if (EmptyFallbackRead.of(node) case final read?
        when read.fallback is SimpleStringLiteral) {
      rule.reportAtNode(
        node,
        arguments: [read.member, read.rewrite((node) => node.toSource()).code],
      );
    }
  }
}

/// Rewrites `(x ?? <empty literal>).isEmpty` to `x?.isEmpty ?? true`, and
/// `isNotEmpty` and `length` the same way, for this rule and for
/// `avoid_empty_collection_fallback`, which reports the parenthesized `??`.
class MoveFallbackToChainEnd({required super.context}) extends ReplacementFix {
  @override
  FixKind get fixKind => const .new(
    'ciach_lints.fix.moveFallbackToChainEnd',
    DartFixKindPriority.standard,
    "Replace with '{0}'",
  );

  @override
  late final replacement = EmptyFallbackRead.of(node)
      ?.rewrite(utils.getNodeText);
}

/// A read of `isEmpty`, `isNotEmpty` or `length` from `(x ?? <empty>)`, the
/// [access], where the [fallback] is `''`, `[]`, `const []`, `<T>[]`, `{}`
/// or `const {}` and [nullable] is `x`.
class EmptyFallbackRead._({
  required final PropertyAccess access,
  required final Expression nullable,
  required final Expression fallback,
}) {
  /// The read that [node] is, or the read whose target [node] is when
  /// [node] is the parenthesized `??`; `null` when there is none.
  static EmptyFallbackRead? of(AstNode node) {
    final access = switch (node) {
      final PropertyAccess access => access,
      ParenthesizedExpression(parent: final PropertyAccess access)
          when access.target == node =>
        access,
      _ => null,
    };
    if (access
        case PropertyAccess(
          isCascaded: false,
          operator: Token(type: .PERIOD),
          target: ParenthesizedExpression(
            expression: BinaryExpression(
              operator: Token(type: .QUESTION_QUESTION),
              leftOperand: Expression(staticType: final type?) &&
                  final nullable,
              rightOperand: final fallback,
            ),
          ),
          :final propertyName,
        )
        when _isEmptyLiteral(fallback) &&
            _emptyValues.containsKey(propertyName.name) &&
            _isSdkMember(propertyName.element) &&
            !propertyName.inSetterContext() &&
            libraryOf(node).typeSystem.isPotentiallyNullable(type)) {
      return ._(access: access, nullable: nullable, fallback: fallback);
    }
    return null;
  }

  /// The name of the member that [access] reads.
  String get member => access.propertyName.name;

  /// The replacement of [access] with a null-aware chain, with [text] giving
  /// a node's source: `x?.isEmpty ?? true`, in parentheses where the code
  /// around [access] would otherwise bind tighter than `??`.
  Replacement rewrite(String Function(AstNode node) text) {
    final receiver = asReceiver(nullable, text(nullable));
    final chain = '$receiver?.$member ?? ${_emptyValues[member]}';
    return .new(
      range: range.node(access),
      code: _bindsTighter(access) ? '($chain)' : chain,
    );
  }

  /// The value that each member has on an empty string or collection.
  static const _emptyValues = {
    'isEmpty': 'true',
    'isNotEmpty': 'false',
    'length': '0',
  };

  static bool _isEmptyLiteral(Expression fallback) => switch (fallback) {
    SimpleStringLiteral(value: '') ||
    ListLiteral(elements: []) ||
    SetOrMapLiteral(elements: []) => true,
    _ => false,
  };

  /// Whether [element] is the member of an SDK type, such as `String.isEmpty`
  /// or `Iterable.length`, rather than an extension getter with any value.
  static bool _isSdkMember(Element? element) => switch (element) {
    GetterElement(enclosingElement: InterfaceElement(:final library)) =>
      library.uri.isScheme('dart'),
    _ => false,
  };

  /// Whether the code around [node] binds tighter than `??`, as `!` in
  /// `!(x ?? '').isEmpty` and `+` in `(x ?? '').length + 1` do.
  static bool _bindsTighter(Expression node) => switch (node.parent) {
    BinaryExpression() ||
    PrefixExpression() ||
    PostfixExpression() ||
    AsExpression() ||
    IsExpression() ||
    AwaitExpression() ||
    CascadeExpression() => true,
    PropertyAccess(:final target) ||
    MethodInvocation(:final target) ||
    IndexExpression(:final target) => target == node,
    FunctionExpressionInvocation(:final function) => function == node,
    _ => false,
  };
}
