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
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type_provider.dart';
import 'package:analyzer/error/error.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:analyzer_plugin/utilities/fixes/fixes.dart';
import 'package:analyzer_plugin/utilities/range_factory.dart';
import 'package:ciach_lints/src/name_chains.dart';
import 'package:ciach_lints/src/source_text.dart';
import 'package:collection/collection.dart';

/// Flags a conditional expression that picks the smaller or the larger of
/// two `int` or two `double` values, such as `a < b ? a : b`, which
/// `min(a, b)` or `max(a, b)` from `dart:math` says.
///
/// For `double` values, `min` and `max` differ from the comparison on `NaN`
/// and on `-0.0` and `0.0`, so those get no fix. `num` values aren't flagged:
/// for `1` and `1.0`, the two can also return values of different types.
class PreferMinMax() extends AnalysisRule {
  this : super(name: code.lowerCaseName, description: code.problemMessage);

  static const code = LintCode(
    'prefer_min_max',
    "'{0}' returns the same value{1}.",
    correctionMessage: "Try replacing the conditional expression with '{0}'.",
    severity: .WARNING,
  );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    registry.addConditionalExpression(this, _Visitor(this, context));
  }
}

class _Visitor(final AnalysisRule rule, final RuleContext context)
    extends SimpleAstVisitor<void> {
  @override
  void visitConditionalExpression(ConditionalExpression node) {
    if (context.currentUnit case final unit?) {
      if (MinMaxRewrite.of(node, context.typeProvider, unit.content)
          case final rewrite?) {
        rule.reportAtNode(node, arguments: [rewrite.code, rewrite.exception]);
      }
    }
  }
}

/// Replaces the flagged conditional expression with the call of `min` or
/// `max`, and imports `dart:math` when the file doesn't. It leaves `double`
/// values alone, for which the call can return another value.
class ReplaceWithMinMax({required super.context})
    extends ResolvedCorrectionProducer {
  static const kind = FixKind(
    'ciach_lints.fix.replaceWithMinMax',
    DartFixKindPriority.standard,
    "Replace with '{0}'",
  );

  late final _rewrite = switch (node) {
    final ConditionalExpression expression => MinMaxRewrite.of(
      expression,
      typeProvider,
      unitResult.content,
    ),
    _ => null,
  };

  @override
  CorrectionApplicability get applicability => .automatically;

  @override
  FixKind get fixKind => kind;

  @override
  List<String> get fixArguments => [?_rewrite?.code];

  @override
  Future<void> compute(ChangeBuilder builder) async {
    if (_rewrite case final rewrite? when rewrite.isExact) {
      await builder.addDartFileEdit(file, (builder) {
        if (rewrite.needsImport) {
          builder.importLibrary(_math);
        }
        builder.addSimpleReplacement(range.node(node), rewrite.code);
      });
    }
  }
}

final _math = Uri.parse('dart:math');

/// The [code] of the call of `min` or `max` that replaces a flagged
/// conditional expression, whether it [needsImport] of `dart:math`, and
/// whether it [isExact], so that it returns the same value for all operands.
class MinMaxRewrite._({
  required final String code,
  required final bool needsImport,
  required final bool isExact,
}) {
  /// The rewrite of [node], or `null` when [node] doesn't pick the smaller or
  /// the larger of two `int` or two `double` names or literals, when it must
  /// be a constant, or when the name of the function would refer to another
  /// declaration. [content] is the file's text.
  static MinMaxRewrite? of(
    ConditionalExpression node,
    TypeProvider typeProvider,
    String content,
  ) {
    if (node
        case ConditionalExpression(
          condition: BinaryExpression(
            :final leftOperand,
            :final operator,
            :final rightOperand,
          ),
          :final thenExpression,
          :final elseExpression,
        )
        when leftOperand.staticType == rightOperand.staticType &&
            (leftOperand.staticType == typeProvider.intType ||
                leftOperand.staticType == typeProvider.doubleType) &&
            _isPlain(leftOperand) &&
            _isPlain(rightOperand) &&
            !_mayHaveToBeConstant(node) &&
            !containsComments(node.beginToken, node.endToken)) {
      final left = sourceOf(leftOperand, content);
      final right = sourceOf(rightOperand, content);
      final picked = (
        sourceOf(thenExpression, content),
        sourceOf(elseExpression, content),
      );
      final picksLeft = picked == (left, right);
      final picksRight = picked == (right, left);
      final function = switch (operator.type) {
        .LT || .LT_EQ when picksLeft => 'min',
        .GT || .GT_EQ when picksRight => 'min',
        .GT || .GT_EQ when picksLeft => 'max',
        .LT || .LT_EQ when picksRight => 'max',
        _ => null,
      };
      if (function != null) {
        if (_MathReference.of(function, node) case final reference?) {
          return ._(
            code: '${reference.name}($left, $right)',
            needsImport: reference.needsImport,
            isExact: leftOperand.staticType == typeProvider.intType,
          );
        }
      }
    }
    return null;
  }

  /// The operands for which the call can return another value, for the end of
  /// the lint's message, or an empty string when it [isExact].
  String get exception =>
      isExact ? '' : ", except when an operand is 'NaN' or both are zero";
}

/// Whether [operand] is a name chain or a number literal, which evaluates
/// to the same value each time. The conditional expression evaluates the
/// operand that it picks twice, and `min` or `max` once.
bool _isPlain(Expression operand) => switch (operand) {
  IntegerLiteral() ||
  DoubleLiteral() ||
  PrefixExpression(
    operator: Token(type: .MINUS),
    operand: IntegerLiteral() || DoubleLiteral(),
  ) => true,
  _ => isNameChain(operand),
};

/// Whether [node] stands where Dart may require a constant expression, which
/// a call of `min` or `max` isn't: in a constant context, a default value, a
/// constructor's initializer list or an instance field's initializer, which
/// a `const` constructor makes constant.
bool _mayHaveToBeConstant(Expression node) =>
    node.inConstantContext ||
    node.thisOrAncestorMatching(
          (ancestor) => switch (ancestor) {
            FormalParameterDefaultClause() ||
            ConstructorInitializer() ||
            FieldDeclaration(isStatic: false) => true,
            _ => false,
          },
        ) !=
        null;

/// The name that refers to the [function] `min` or `max` from `dart:math`
/// at a flagged expression, with the [prefix] of the import of `dart:math`,
/// if it has one, and whether the reference [needsImport] of `dart:math`.
final class _MathReference._({
  required final String function,
  required final String? prefix,
  required final bool needsImport,
}) {
  /// The reference to [function] at [node], or `null` when no name can refer
  /// to it without a change to the imports beyond a plain import of
  /// `dart:math`, or when a declaration around [node] would hide it.
  static _MathReference? of(String function, Expression node) {
    final fragment = (node.root as CompilationUnit).declaredFragment!;
    final imports = fragment.libraryImports.where(
      (import) => import.importedLibrary?.uri == _math,
    );
    final _MathReference? reference = switch (fragment.scope
        .lookup(function)
        .getter) {
      final Element element when element.library?.uri == _math => ._(
        function: function,
        prefix: null,
        needsImport: false,
      ),
      Element() => null,
      null when imports.isEmpty => ._(
        function: function,
        prefix: null,
        needsImport: true,
      ),
      // `dart:math` is imported with a prefix, or with combinators that hide
      // [function].
      null => switch (imports.firstWhereOrNull(
        (import) => import.combinators.isEmpty,
      )) {
        LibraryImport(prefix: PrefixFragment(name: final prefix?)) => ._(
          function: function,
          prefix: prefix,
          needsImport: false,
        ),
        _ => null,
      },
    };
    final declaration = node.thisOrAncestorOfType<CompilationUnitMember>();
    if (reference == null ||
        declaration == null ||
        _declares(declaration, reference.prefix ?? function)) {
      return null;
    }
    return reference;
  }

  /// The code that refers to the function, such as `min` or `math.min`.
  String get name => prefix == null ? function : '$prefix.$function';
}

/// Whether [declaration] or any declaration inside it has the [name], which
/// would hide a top-level declaration of that name.
bool _declares(CompilationUnitMember declaration, String name) {
  final visitor = _DeclarationNames(name);
  declaration.accept(visitor);
  return visitor.found;
}

/// Finds a declaration with the [name] among the nodes that it visits.
final class _DeclarationNames(final String name)
    extends GeneralizingAstVisitor<void> {
  bool found = false;

  @override
  void visitNode(AstNode node) {
    if (node
        case FragmentDeclaringNode(
          declaredFragment: Fragment(name: final declared),
        )
        when declared == name) {
      found = true;
    }
    super.visitNode(node);
  }
}
