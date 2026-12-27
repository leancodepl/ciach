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
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart';
import 'package:analyzer_plugin/utilities/fixes/fixes.dart';
import 'package:analyzer_plugin/utilities/range_factory.dart';
import 'package:ciach_lints/src/replacement_fix.dart';
import 'package:ciach_lints/src/string_pieces.dart';

/// The longest line that a string may be split to stay within.
const _maxLineLength = 120;

/// Flags adjacent string literals whose joined line fits in 120 columns, and
/// asks for one literal instead.
///
/// The joined line is the text before the first literal on its line, the
/// joined literal, and the text after the last literal on its line: `  'a '`
/// and `'b',` on two lines join into `  'a b',`. Adjacent strings with a
/// multi-line literal or a comment between them are never flagged.
class PreferSingleStringLiteral() extends AnalysisRule {
  this : super(name: code.lowerCaseName, description: code.problemMessage);

  static const code = LintCode(
    'prefer_single_string_literal',
    'These adjacent strings fit in 120 columns as one literal.',
    correctionMessage: 'Try replacing them with {0}.',
    severity: .WARNING,
  );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    registry.addAdjacentStrings(this, _Visitor(this, context));
  }
}

class _Visitor(final AnalysisRule rule, final RuleContext context)
    extends SimpleAstVisitor<void> {
  @override
  void visitAdjacentStrings(AdjacentStrings node) {
    if (context.currentUnit case final unit?) {
      final content = unit.content;
      if (joinedLiteral(node, content) case final joined?
          when _joinedLineLength(node, joined.code, content) <=
              _maxLineLength) {
        rule.reportAtNode(node, arguments: [joined.code]);
      }
    }
  }
}

/// Replaces the flagged adjacent strings with one literal.
class JoinAdjacentStrings({required super.context}) extends ReplacementFix {
  @override
  FixKind get fixKind => const .new(
    'ciach_lints.fix.joinAdjacentStrings',
    DartFixKindPriority.standard,
    'Replace with {0}',
  );

  @override
  late final replacement = switch (node) {
    final AdjacentStrings strings => joinedLiteral(strings, unitResult.content),
    _ => null,
  };
}

/// The replacement of [node] with one literal, or `null` when one of its
/// strings is multi-line or a comment sits between two of them. [content] is
/// the file's text.
///
/// The literal is raw only when every string is raw with the same quote. It
/// is single-quoted unless its text has a `'` and no `"`, and a `$name`
/// interpolation followed by a letter, digit or `_` becomes `${name}`.
Replacement? joinedLiteral(AdjacentStrings node, String content) {
  final strings = node.strings.whereType<SingleStringLiteral>().toList();
  if (strings.length < node.strings.length ||
      strings.any((string) => string.isMultiline) ||
      strings
          .skip(1)
          .any((string) => string.beginToken.precedingComments != null)) {
    return null;
  }
  final first = strings.first;
  if (strings.every(
    (string) => string.isRaw && string.isSingleQuoted == first.isSingleQuoted,
  )) {
    final quote = first.isSingleQuoted ? "'" : '"';
    final text = strings
        .map(
          (string) =>
              content.substring(string.contentsOffset, string.contentsEnd),
        )
        .join();
    return .new(range: range.node(node), code: 'r$quote$text$quote');
  }
  final pieces = [
    for (final string in strings) ...stringPiecesOf(string, content),
  ];
  final chars = pieces
      .whereType<CharPiece>()
      .map((piece) => piece.char)
      .toSet();
  final quote = chars.contains("'") && !chars.contains('"') ? '"' : "'";
  final text = [
    for (final (i, piece) in pieces.indexed)
      switch ((piece, pieces.elementAtOrNull(i + 1))) {
        (InterpolationPiece(:final name?), CharPiece(:final char))
            when _identifierPart.hasMatch(char) =>
          '\${$name}',
        (CharPiece(:final char), _) when _needsEscape(char, quote) => '\\$char',
        (CharPiece(:final char), _) => char,
        (EscapePiece(:final source) || InterpolationPiece(:final source), _) =>
          source,
      },
  ].join();
  return .new(range: range.node(node), code: '$quote$text$quote');
}

/// Whether [char] needs a backslash in a literal delimited by [quote].
bool _needsEscape(String char, String quote) =>
    char == quote || char == r'\' || char == r'$';

/// Matches a character that would continue the name of a `$name`
/// interpolation.
final _identifierPart = RegExp('[A-Za-z0-9_]');

/// The length of the line that [joined] would take [node]'s place on.
int _joinedLineLength(AdjacentStrings node, String joined, String content) {
  final lineStart = content.lastIndexOf('\n', node.offset - 1) + 1;
  final lineEnd = switch (content.indexOf('\n', node.end)) {
    -1 => content.length,
    final end => end,
  };
  return node.offset - lineStart + joined.length + lineEnd - node.end;
}
