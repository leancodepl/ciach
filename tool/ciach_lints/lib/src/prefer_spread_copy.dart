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
import 'package:analyzer/error/error.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:analyzer_plugin/utilities/fixes/fixes.dart';
import 'package:analyzer_plugin/utilities/range_factory.dart';
import 'package:ciach_lints/src/source_text.dart';

/// Flags a call of `List.of`, `Set.of` or `Map.of`, also as a dot shorthand,
/// that only copies a collection. A literal with a spread, such as `[...xs]`,
/// makes the same copy.
class PreferSpreadCopy() extends AnalysisRule {
  this : super(name: code.lowerCaseName, description: code.problemMessage);

  static const code = LintCode(
    'prefer_spread_copy',
    "'{0}' only copies the collection, which a literal with a spread can do.",
    correctionMessage: "Try replacing the call with '{1}'.",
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
      if (SpreadCopy.of(node, unit.content) case final copy?) {
        rule.reportAtNode(
          node,
          arguments: [copy.constructor, copy.codeIn(unit.content)],
        );
      }
    }
  }
}

/// Replaces the flagged constructor call with a literal that has a spread.
class ReplaceWithSpread({required super.context})
    extends ResolvedCorrectionProducer {
  static const kind = FixKind(
    'ciach_lints.fix.replaceWithSpread',
    DartFixKindPriority.standard,
    "Replace with '{0}'",
  );

  late final _copy = switch (node) {
    final Expression expression => SpreadCopy.of(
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
  List<String> get fixArguments => [?_copy?.codeIn(unitResult.content)];

  @override
  Future<void> compute(ChangeBuilder builder) async {
    if (_copy case SpreadCopy(:final start, :final source, :final end)) {
      // Leaves the copied collection as it is, because it can have a flagged
      // call too.
      await builder.addDartFileEdit(
        file,
        (builder) => builder
          ..addSimpleReplacement(range.startStart(node, source), start)
          ..addSimpleReplacement(range.endEnd(source, node), end),
      );
    }
  }
}

/// The literal that makes the same copy as a flagged call: [start], then
/// [source], then [end].
class SpreadCopy._({
  /// The constructor that the call names, such as `List.of`, also when the
  /// call is a dot shorthand.
  required final String constructor,

  /// The code before [source], such as `<num>[...`.
  required final String start,

  /// The collection that is copied.
  required final Expression source,

  /// The code after [source], such as `]`.
  required final String end,
}) {
  /// Returns the whole literal. [content] is the text of the file.
  String codeIn(String content) => '$start${sourceOf(source, content)}$end';

  /// Returns the literal for [node], or `null` when [node] isn't a call that a
  /// literal can replace. [content] is the text of the file.
  static SpreadCopy? of(Expression node, String content) => switch (node) {
    InstanceCreationExpression(
      constructorName: ConstructorName(
        // A typedef such as `typedef Nums = List<num>` sets the type of the
        // elements, which the literal would infer from the collection.
        type: NamedType(element: InterfaceElement(), :final typeArguments),
        :final element,
      ),
      :final argumentList,
    ) =>
      _of(node, element, typeArguments, argumentList, content),
    DotShorthandConstructorInvocation(
      constructorName: SimpleIdentifier(:final element),
      :final argumentList,
    ) =>
      _of(node, element, null, argumentList, content),
    _ => null,
  };

  static SpreadCopy? _of(
    Expression node,
    Element? constructor,
    TypeArgumentList? typeArguments,
    ArgumentList argumentList,
    String content,
  ) {
    if ((constructor, argumentList.arguments)
        case (
          ConstructorElement(
            name: 'of',
            enclosingElement: InterfaceElement(name: final collection?),
            library: LibraryElement(isDartCore: true),
          ),
          // A second argument is `growable`.
          [final Expression source],
        )
        // The type of the source decides whether `{...source}` is a set or a
        // map.
        when source.staticType is! DynamicType &&
            !containsComments(node.beginToken, source.beginToken) &&
            !containsComments(source.endToken, node.endToken)) {
      final types = typeArguments == null
          ? ''
          : sourceOf(typeArguments, content);
      return switch (collection) {
        'List' => ._(
          constructor: 'List.of',
          start: '$types[...',
          source: source,
          end: ']',
        ),
        'Set' || 'Map' when types.isNotEmpty || !_startsStatement(node) => ._(
          constructor: '$collection.of',
          start: '$types{...',
          source: source,
          end: '}',
        ),
        _ => null,
      };
    }
    return null;
  }

  /// Whether a statement starts with [node]. A `{` there starts a block.
  static bool _startsStatement(Expression node) =>
      node.thisOrAncestorOfType<Statement>()?.beginToken == node.beginToken;
}
