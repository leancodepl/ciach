/*
 * AI-Provenance:
 *   harness: Claude Code
 */

import 'package:analysis_server_plugin/edit/dart/dart_fix_kind_priority.dart';
import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart';
import 'package:analyzer_plugin/utilities/fixes/fixes.dart';
import 'package:analyzer_plugin/utilities/range_factory.dart';
import 'package:ciach_lints/src/replacement_fix.dart';
import 'package:ciach_lints/src/string_pieces.dart';

/// Flags a single-line string literal with two or more interior `\n` escapes,
/// and asks for a `'''` string instead.
///
/// A final `\n` is not interior, and one interior newline is fine: that is
/// usually a reason message or a two-line fixture, which reads well inline.
/// Raw and multi-line strings are never flagged.
class PreferMultilineString() extends AnalysisRule {
  this : super(name: code.lowerCaseName, description: code.problemMessage);

  static const code = LintCode(
    'prefer_multiline_string',
    r"This string has {0} interior '\n' escapes.",
    correctionMessage: "Try rewriting it as a ''' multi-line string.",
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
      final newlines = _interiorNewlines(stringPiecesOf(node, unit.content));
      if (newlines >= 2) {
        rule.reportAtNode(node, arguments: [newlines]);
      }
    }
  }
}

/// Rewrites the flagged literal as a `'''` string (`"""` if it contains `'''`):
/// `\n` escapes become line breaks, quote escapes go, the rest stays.
class ConvertToMultilineString({required super.context})
    extends ReplacementFix {
  @override
  FixKind get fixKind => const .new(
    'ciach_lints.fix.convertToMultilineString',
    DartFixKindPriority.standard,
    'Convert to a multi-line string',
  );

  @override
  late final replacement = switch (node) {
    SingleStringLiteral(isRaw: false, isMultiline: false) && final literal =>
      _multilineForm(literal, unitResult.content),
    _ => null,
  };
}

/// The `\n` escapes in [pieces], not counting one ending the string.
int _interiorNewlines(List<StringPiece> pieces) => pieces.reversed
    .skip(1)
    .where((piece) => piece is EscapePiece && piece.source == r'\n')
    .length;

/// The replacement of [literal] with a multi-line string, or `null` if a line
/// would end in whitespace or neither triple quote can delimit the text.
/// [content] is the file's text.
Replacement? _multilineForm(SingleStringLiteral literal, String content) {
  final text = stringPiecesOf(literal, content)
      .map(
        (piece) => switch (piece) {
          EscapePiece(source: r'\n') => '\n',
          // A quote needs no escape in a multi-line string.
          CharPiece(char: (r'\' || r'$') && final char) => '\\$char',
          CharPiece(:final char) => char,
          EscapePiece(:final source) ||
          InterpolationPiece(:final source) => source,
        },
      )
      .join();
  final quotes = ["'''", '"""']
      .where((quotes) => !text.contains(quotes) && !text.endsWith(quotes[0]))
      .firstOrNull;
  if (quotes == null) {
    return null;
  }
  final result = '$quotes\n$text$quotes';
  final hasTrailingWhitespace = result
      .split('\n')
      .any((line) => line.endsWith(' ') || line.endsWith('\t'));
  return hasTrailingWhitespace
      ? null
      : .new(range: range.node(literal), code: result);
}
