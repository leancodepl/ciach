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
import 'package:analyzer/error/error.dart';
import 'package:analyzer/source/source_range.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:analyzer_plugin/utilities/fixes/fixes.dart';
import 'package:analyzer_plugin/utilities/range_factory.dart';
import 'package:collection/collection.dart';

/// Flags a run of neighboring switch arms that have the same body, which
/// `CLAUDE.md` wants as one arm whose patterns are joined with `||`. When the
/// run ends with `_` or `default`, which matches everything the arms before
/// it match, those arms are redundant instead.
///
/// The arms of a run have no `when` clause and bind the same variables with
/// the same types, as a `||` pattern requires. Every expression in their
/// bodies has the same type in each arm: in `int() => o.abs()` and
/// `double() => o.abs()`, `o` has two types, and `int() || double()` gives it
/// neither. The first arm that repeats a body is flagged, once per run.
class MergeIdenticalSwitchArms() extends AnalysisRule {
  this : super(name: code.lowerCaseName, description: code.problemMessage);

  static const code = LintCode(
    'merge_identical_switch_arms',
    'This arm has the same body as the arm before it.',
    correctionMessage: 'Try {0}.',
    severity: .WARNING,
  );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    final visitor = _Visitor(this);
    registry
      ..addSwitchExpression(this, visitor)
      ..addSwitchStatement(this, visitor);
  }
}

class _Visitor(final AnalysisRule rule) extends SimpleAstVisitor<void> {
  @override
  void visitSwitchExpression(SwitchExpression node) => _report(node);

  @override
  void visitSwitchStatement(SwitchStatement node) => _report(node);

  void _report(AstNode node) {
    for (final run in ArmRun.allIn(node)) {
      rule.reportAtNode(run.arms[1].node, arguments: [run.advice]);
    }
  }
}

/// Merges the run of arms that starts before the flagged arm.
class MergeSwitchArms({required super.context})
    extends ResolvedCorrectionProducer {
  static const kind = FixKind(
    'ciach_lints.fix.mergeSwitchArms',
    DartFixKindPriority.standard,
    '{0}',
  );

  late final _run = switch (node.thisOrAncestorMatching(
    (node) => node is SwitchExpression || node is SwitchStatement,
  )) {
    final AstNode switchNode => ArmRun.allIn(
      switchNode,
    ).where((run) => run.arms[1].node == node).firstOrNull,
    _ => null,
  };

  @override
  CorrectionApplicability get applicability => .automatically;

  @override
  FixKind get fixKind => kind;

  @override
  List<String> get fixArguments => [?_run?.fixTitle];

  @override
  Future<void> compute(ChangeBuilder builder) async {
    if (_run case final run?) {
      await builder.addDartFileEdit(file, (builder) {
        for (final edit in run.edits) {
          builder.addSimpleReplacement(edit.range, edit.code);
        }
      });
    }
  }
}

/// A variable that a pattern binds.
final class _Variable({
  required final String name,
  required final DartType type,
  required final bool isFinal,
}) {
  @override
  bool operator ==(Object other) =>
      other is _Variable &&
      other.name == name &&
      other.type == type &&
      other.isFinal == isFinal;

  @override
  int get hashCode => Object.hash(name, type, isFinal);
}

/// An arm of a switch expression or a member of a switch statement: its
/// [pattern], or `null` for `default`, and the expression or the statements
/// of its [body]. It [canMerge] when nothing but its pattern and body sets it
/// apart.
final class _Arm({
  required final AstNode node,
  required final DartPattern? pattern,
  required final bool canMerge,
  required final List<AstNode> body,
}) {
  /// The arms of [node], a switch expression or statement.
  static List<_Arm> allIn(AstNode node) => switch (node) {
    SwitchExpression(:final cases) => [
      for (final arm in cases)
        .new(
          node: arm,
          pattern: arm.guardedPattern.pattern,
          canMerge: arm.guardedPattern.whenClause == null,
          body: [arm.expression],
        ),
    ],
    SwitchStatement(:final members) => [
      for (final member in members)
        .new(
          node: member,
          pattern: switch (member) {
            SwitchPatternCase(:final guardedPattern) => guardedPattern.pattern,
            SwitchCase() || SwitchDefault() => null,
          },
          // A labeled member, and a constant case of a language version
          // before patterns, can't join a `||` pattern.
          canMerge:
              member.labels.isEmpty &&
              switch (member) {
                SwitchPatternCase(:final guardedPattern) =>
                  guardedPattern.whenClause == null,
                SwitchDefault() => true,
                SwitchCase() => false,
              },
          body: member.statements,
        ),
    ],
    _ => const [],
  };

  /// Whether this arm matches every value: `_` or `default`.
  bool get matchesAll => switch ((node, pattern)) {
    (SwitchDefault(), _) || (_, WildcardPattern(type: null)) => true,
    _ => false,
  };

  /// The variables that [pattern] binds.
  late final Set<_Variable> variables = () {
    final collector = _Variables();
    pattern?.accept(collector);
    return collector.variables;
  }();

  /// The lexemes of [body], which leave out comments.
  late final List<String> _lexemes = [
    for (final node in body) ..._lexemesOf(node),
  ];

  /// The types of the expressions in [body], in source order.
  late final List<DartType?> _types = () {
    final collector = _ExpressionTypes();
    for (final node in body) {
      node.accept(collector);
    }
    return collector.types;
  }();

  /// Whether this arm and the [next] one can be one arm. Only the last arm
  /// of a run can be `default`.
  bool mergesWith(_Arm next) =>
      canMerge &&
      next.canMerge &&
      pattern != null &&
      body.isNotEmpty &&
      const ListEquality<String>().equals(_lexemes, next._lexemes) &&
      const ListEquality<DartType?>().equals(_types, next._types) &&
      variables.length == next.variables.length &&
      variables.containsAll(next.variables);
}

/// A run of neighboring [arms] with the same body.
final class ArmRun._(final List<_Arm> arms) {
  /// The runs of arms in [node], a switch expression or statement.
  static Iterable<ArmRun> allIn(AstNode node) sync* {
    final arms = _Arm.allIn(node);
    var start = 0;
    for (var i = 1; i <= arms.length; i++) {
      if (i == arms.length || !arms[i - 1].mergesWith(arms[i])) {
        if (i - start >= 2) {
          yield ArmRun._(arms.sublist(start, i));
        }
        start = i;
      }
    }
  }

  /// Whether the last arm matches every value, so that the others are
  /// redundant.
  bool get _endsWithCatchAll => arms.last.matchesAll;

  /// The joined patterns, quoted, for the messages: `'A || B'`.
  String get _joined =>
      "'${arms.map((arm) => arm.pattern?.toSource() ?? 'default').join(' || ')}'";

  /// What to do, for the correction message.
  String get advice => _endsWithCatchAll
      ? 'removing the arms before the last one, which matches what they match'
      : 'joining the patterns into $_joined';

  /// The title of the fix.
  String get fixTitle => _endsWithCatchAll
      ? 'Remove the arms that the last arm covers'
      : 'Join the patterns into $_joined';

  /// The edits that merge the run.
  Iterable<({SourceRange range, String code})> get edits sync* {
    if (_endsWithCatchAll) {
      yield (
        range: range.startStart(arms.first.node, arms.last.node),
        code: '',
      );
    } else {
      for (final (i, arm) in arms.indexed.skip(1)) {
        // Every arm but the last of a run has a pattern, and this run has no
        // `default`, which is only ever last.
        yield (
          range: range.endStart(arms[i - 1].pattern!, arm.pattern!),
          code: ' || ',
        );
      }
    }
  }
}

/// The lexemes of the tokens of [node], which leave out comments.
Iterable<String> _lexemesOf(AstNode node) sync* {
  for (var token = node.beginToken; ; token = token.next!) {
    yield token.lexeme;
    if (token == node.endToken) {
      return;
    }
  }
}

/// Collects the types of the expressions in a node.
class _ExpressionTypes() extends GeneralizingAstVisitor<void> {
  final types = <DartType?>[];

  @override
  void visitExpression(Expression node) {
    types.add(node.staticType);
    super.visitExpression(node);
  }
}

/// Collects the variables that a pattern binds.
class _Variables() extends RecursiveAstVisitor<void> {
  final variables = <_Variable>{};

  @override
  void visitDeclaredVariablePattern(DeclaredVariablePattern node) {
    if (node.declaredFragment?.element case final element?) {
      variables.add(
        .new(
          name: element.displayName,
          type: element.type,
          isFinal: element.isFinal,
        ),
      );
    }
    super.visitDeclaredVariablePattern(node);
  }
}
