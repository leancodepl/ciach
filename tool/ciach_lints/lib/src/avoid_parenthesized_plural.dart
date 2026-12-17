/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart';

/// Flags a word that `(s)` or `(es)` follows in a string literal, as in
/// `'$n file(s)'` or `'$n match(es)'`. `plural(n, 'file', 'files')` from
/// `lib/src/util/plural.dart` writes the form that fits the count.
///
/// Raw and multi-line strings are never flagged, because they mostly hold
/// regular expressions and Dart code, where `print(s)` is a call.
class AvoidParenthesizedPlural() extends AnalysisRule {
  this : super(name: code.lowerCaseName, description: code.problemMessage);

  static const code = LintCode(
    'avoid_parenthesized_plural',
    "'{0}' writes the singular and the plural form of the noun.",
    correctionMessage: "Try 'plural' from 'lib/src/util/plural.dart', which writes the form that fits the count.",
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
      ..addSimpleStringLiteral(this, visitor)
      ..addStringInterpolation(this, visitor);
  }
}

class _Visitor(final AnalysisRule rule, final RuleContext context)
    extends SimpleAstVisitor<void> {
  @override
  void visitSimpleStringLiteral(SimpleStringLiteral node) => _check(node);

  @override
  void visitStringInterpolation(StringInterpolation node) => _check(node);

  void _check(SingleStringLiteral node) {
    if (node.isRaw || node.isMultiline) {
      return;
    }
    if (context.currentUnit case final unit?) {
      for (final (:offset, :end) in _textRanges(node)) {
        final text = unit.content.substring(offset, end);
        for (final match in _parenthesizedPlural.allMatches(text)) {
          rule.reportAtOffset(
            offset + match.start,
            match.end - match.start,
            arguments: [match[0]!],
          );
        }
      }
    }
  }
}

/// The source ranges of the text in [literal], without its quotes and
/// interpolations.
Iterable<({int offset, int end})> _textRanges(SingleStringLiteral literal) =>
    switch (literal) {
      SimpleStringLiteral(:final contentsOffset, :final contentsEnd) => [
        (offset: contentsOffset, end: contentsEnd),
      ],
      StringInterpolation(:final elements) =>
        elements.whereType<InterpolationString>().map(
          (element) =>
              (offset: element.contentsOffset, end: element.contentsEnd),
        ),
    };

/// A word and the `(s)` or `(es)` after it, as in `file(s)` or `match(es)`.
/// Dart code in a string, such as `int.parse(s);`, doesn't match: the word
/// must start the text or follow whitespace, and the parentheses must end the
/// text or come before whitespace, a comma, a colon, `!`, `?` or a period
/// that ends a sentence.
final _parenthesizedPlural = RegExp(
  r'(?<!\S)[A-Za-z][a-z]+\(e?s\)(?=$|\s|[,:!?]|\.(?!\w))',
);
