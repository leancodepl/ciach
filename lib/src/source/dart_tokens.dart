/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

/// The tokens of Dart source, with each bracket paired to the one that closes
/// it. They tell where code is, also before the analysis server starts and
/// after it stops; only the server tells what a name refers to.
library;

import 'package:ciach/src/util/extensions.dart';
import 'package:ciach/src/util/parsers.dart';
import 'package:collection/collection.dart';
import 'package:petitparser/petitparser.dart' hide Token;

enum TokenKind {
  /// An identifier or a keyword.
  word,
  number,

  /// A string literal. One with an interpolation has a token for each of its
  /// quotes, and for each part of its text.
  string,
  symbol,
}

/// What [_DartGrammar] reads.
sealed class _Node {}

/// A comment and the offset at which it starts.
typedef CommentAt = ({int offset, String text});

final class _Comment extends _Node {
  _Comment(this.comment);

  final CommentAt comment;
}

/// Neighboring [nodes] without brackets around them.
final class _Nodes extends _Node {
  _Nodes(this.nodes);

  final List<_Node> nodes;
}

/// The [nodes] between two brackets, or between the quotes of a string with an
/// interpolation. Also a list of types between `<` and `>`.
final class _Group extends _Node {
  _Group(this.open, this.nodes, this.close);

  final Token open;
  final List<_Node> nodes;
  final Token close;
}

/// An annotation: its `@` and the [nodes] after it.
final class _Annotation extends _Node {
  _Annotation(this.at, this.nodes);

  final Token at;
  final List<_Node> nodes;
}

/// A bracket, a quote or a `/*` without its other end.
final class _Unpaired extends _Node {
  _Unpaired(this.token);

  final Token token;
}

/// A token of Dart code. Comments aren't tokens; the token after them has them.
final class Token extends _Node {
  Token._(this.kind, this.offset, this._text);

  final TokenKind kind;
  final int offset;
  final String _text;

  /// The comments between the previous token and this one.
  List<CommentAt> comments = const [];

  /// The bracket around this token: `(`, `[`, `{`, the `${` of a string, or the
  /// quote before an interpolation. The closing bracket has the same one as its
  /// opening bracket.
  Token? opener;

  Token? previous;
  Token? next;

  /// The closing bracket of an opening one, and the opening bracket of a
  /// closing one. A `<` and a `>` have one when the text between them can be a
  /// list of types. The `@` of an annotation has the last token of it.
  Token? partner;

  /// Whether this is a bracket or a quote that other tokens have as their
  /// [opener].
  bool isOpening = false;

  /// Whether this is the [partner] of an opening bracket or quote.
  bool isClosing = false;

  /// The word, number or symbol, or an empty string for a string literal, whose
  /// text can look like any of them.
  String get lexeme => kind == .string ? '' : _text;

  int get end => offset + _text.length;

  bool get isWord => kind == .word;

  bool isAny(Set<String> lexemes) => lexemes.contains(lexeme);

  /// The next token with the same [opener], past the brackets that this one
  /// opens. `null` at the end of the bracket around this token.
  Token? get sibling => switch (isOpening ? partner?.next : next) {
    final next? when !next.isClosing => next,
    _ => null,
  };

  /// The previous token with the same [opener], past the brackets that this one
  /// closes.
  Token? get previousSibling =>
      switch (isClosing ? partner?.previous : previous) {
        final previous? when !previous.isOpening => previous,
        _ => null,
      };

  /// The first token in the brackets that this one opens, or `null` when they
  /// are empty.
  Token? get inside => switch (next) {
    final next? when !next.isClosing => next,
    _ => null,
  };

  /// This token and those after it with the same [opener].
  Iterable<Token> get siblings sync* {
    for (Token? token = this; token != null; token = token.sibling) {
      yield token;
    }
  }

  /// This token and those before it with the same [opener], the nearest first.
  Iterable<Token> get previousSiblings sync* {
    for (Token? token = this; token != null; token = token.previousSibling) {
      yield token;
    }
  }

  /// The token after the type arguments that start here, or this token when
  /// none do.
  Token? get afterTypeArguments =>
      lexeme == '<' && partner != null ? partner!.next : this;

  /// The offset of the doc comment before this token, or of the token itself
  /// when it has none.
  int get offsetWithDocComment =>
      comments
          .firstWhereOrNull((comment) => comment.text.startsWith('///'))
          ?.offset ??
      offset;

  /// The value of a string literal without an interpolation or an escape.
  String? get stringValue => kind == .string ? stringLiteralValue(_text) : null;

  /// The value of a string literal, its source when it has an escape, or a part
  /// of a string with an interpolation: `'a$b'` has the text `a`. `null` for a
  /// token that isn't a string.
  String? get text => kind == .string ? stringValue ?? _text : null;

  /// Whether an expression can end with this token, unlike with the `=` before
  /// the dot shorthand in `a = .b`. False for the `>` that ends type arguments.
  bool get canEndExpression =>
      isClosing ||
      lexeme == '!' ||
      kind != .symbol && !isAny(_keywordsBeforeExpression);

  @override
  String toString() => '$_text@$offset';
}

/// The keywords that an expression can follow.
const _keywordsBeforeExpression = {
  ...{'if', 'while', 'for', 'switch', 'return', 'case', 'when', 'in', 'is'},
  ...{'as', 'await', 'yield', 'throw', 'else', 'assert', 'catch', 'const'},
};

/// The tokens of a Dart file.
final class DartTokens {
  DartTokens._(this.all, this.trailingComments, {required this.isBalanced});

  /// Reads the tokens of [content] from [start] on. Their offsets index
  /// [content].
  factory DartTokens.of(String content, {int start = 0}) =>
      _Linker().link(dartGrammar.parse(content, start: start).value);

  /// Reads the tokens of [content] before its first `{` outside other brackets.
  /// Every directive comes before it.
  factory DartTokens.beforeBrace(String content) =>
      _Linker().link(_beforeBrace.parse(content).value);

  final List<Token> all;

  /// The comments after the last token.
  final List<CommentAt> trailingComments;

  /// Whether every bracket, string and comment ends.
  final bool isBalanced;

  Iterable<CommentAt> get comments =>
      all.expand((token) => token.comments).followedBy(trailingComments);

  /// The `//` comments, doc comments included.
  Iterable<CommentAt> get lineComments =>
      comments.where((comment) => comment.text.startsWith('//'));

  /// The comments before the first token.
  List<CommentAt> get headerComments =>
      all.firstOrNull?.comments ?? trailingComments;

  /// The token that starts at [offset].
  Token? at(int offset) => switch (from(offset)) {
    final token? when token.offset == offset => token,
    _ => null,
  };

  /// The first token that starts at or after [offset].
  Token? from(int offset) => all.elementAtOrNull(_indexFrom(offset));

  /// The tokens that start at or after [start] and before [end].
  Iterable<Token> between(int start, int end) =>
      all.skip(_indexFrom(start)).takeWhile((token) => token.offset < end);

  /// The index of the first token that starts at or after [offset].
  int _indexFrom(int offset) =>
      all.firstIndexWhereNot((token) => token.offset < offset);
}

extension StringLiteralTokens on Iterable<Token> {
  /// The value of the string literal that these adjacent ones form, or `null`
  /// when one of them isn't a string literal, or has an interpolation or an
  /// escape.
  String? get stringValue {
    final values = map((token) => token.stringValue).toList();
    return values.contains(null) ? null : values.join();
  }
}

/// The grammar of the tokens of a Dart file.
final dartGrammar = _DartGrammar().build();

final _beforeBrace = _DartGrammar().let(
  (grammar) => grammar.buildFrom(grammar.beforeBrace()),
);

/// Splits Dart source into tokens and comments, and pairs its brackets.
///
/// After a parser fails, the next one reads the same text again. So a parser
/// that reads nested code fails only at its start or when a bracket has no end;
/// otherwise the time would double with each level of nesting.
final class _DartGrammar extends GrammarDefinition<List<_Node>> {
  @override
  Parser<List<_Node>> start() =>
      _file([ref0(node), ref0(unpaired)].toChoiceParser());

  // `_beforeBrace` builds a parser from it with `buildFrom`.
  // ignore: petitparser_tools/unused_parser
  Parser<List<_Node>> beforeBrace() => _file(
    [ref0(node), ref0(unpaired)].toChoiceParser().skip(before: char('{').not()),
  );

  static Parser<List<_Node>> _file(Parser<_Node> node) => _list(
    node,
  ).skip(before: (string('#!') & pattern('^\n\r').star()).optional());

  /// Tokens, comments and groups with whitespace between them.
  Parser<List<_Node>> nodes() => _list(ref0(node));

  static Parser<List<_Node>> _list(Parser<_Node> node) => node
      .skip(after: whitespace().starString())
      .star()
      .skip(before: whitespace().starString());

  Parser<_Node> node() => [
    ref0(name),
    ref0(comment),
    for (final quote in stringQuotes) ...[
      _token(
        .string,
        (string('r$quote') & any().starLazy(string(quote)) & string(quote))
            .flatten(),
      ),
      ref1(plainString, quote),
      ref1(interpolatedString, quote),
    ],
    ref0(number),
    ref2(group, '(', ')'),
    ref2(group, '[', ']'),
    ref2(group, '{', '}'),
    ref0(types),
    ref0(annotation),
    ref0(symbol),
  ].toChoiceParser();

  Parser<_Node> comment() =>
      [
        (string('//') & pattern('^\n\r').star()).flatten(),
        ref0(blockComment).flatten(),
      ].toChoiceParser().token().map(
        (t) => _Comment((offset: t.start, text: t.value)),
      );

  /// Block comments nest.
  Parser<void> blockComment() =>
      string('/*') &
      [
        ref0(blockComment),
        any().skip(before: string('/*').not()),
      ].toChoiceParser().starLazy(string('*/')) &
      string('*/');

  Parser<_Node> plainString(String quote) => _token(
    .string,
    (string(quote) & _text(quote).star() & string(quote)).flatten(),
  );

  Parser<_Node> interpolatedString(String quote) => seq3(
    _token(.string, string(quote)),
    [
      ref2(group, r'${', '}').map((group) => [group]),
      seq2(
        _token(.symbol, char(r'$')),
        _token(.word, word().plusString()),
      ).map2((dollar, name) => [dollar, name]),
      _token(.string, _text(quote).plus().flatten()).map((text) => [text]),
    ].toChoiceParser().star(),
    _token(.string, string(quote)),
  ).map3((open, parts, close) => _Group(open, parts.flattenedToList, close));

  /// A character or an escape in a string with [quote].
  static Parser<void> _text(String quote) => [
    char(r'\') & any(),
    pattern(
      quote.length == 1 ? '^\\\$\n\r$quote' : r'^\$',
    ).skip(before: string(quote).not()),
  ].toChoiceParser();

  Parser<Token> number() {
    final digits = digit() & pattern('0-9_').star();
    final fraction = char('.') & digits;
    return _token(
      .number,
      [
        string('0x', ignoreCase: true) & pattern('0-9a-fA-F_').plus(),
        [digits & fraction.optional(), fraction].toChoiceParser() &
            (pattern('eE') & pattern('+-').optional() & digits).optional(),
      ].toChoiceParser().flatten(),
    );
  }

  Parser<Token> name() => _token(
    .word,
    identifierPart().plusString().skip(
      before: [digit(), char('r') & anyOf('\'"')].toChoiceParser().not(),
    ),
  );

  Parser<_Node> group(String open, String close) => seq3(
    _token(.symbol, string(open)),
    ref0(nodes),
    _token(.symbol, char(close)),
  ).map3(_Group.new);

  /// Type arguments, type parameters, or a text that can be either, such as the
  /// one between the `<` and the `>` of `f(a < b, c > d)`. Without a `>`, as in
  /// `a < b;`, the `<` is a comparison.
  Parser<_Node> types() =>
      seq3(
        _token(.symbol, char('<').skip(after: pattern('<=').not())),
        _list(
          [
            ref0(comment),
            ref0(name),
            ref2(group, '(', ')'),
            ref0(types),
            ref0(annotation),
            _token(.symbol, pattern(',.?').skip(after: pattern('.?0-9').not())),
          ].toChoiceParser(),
        ),
        _token(.symbol, char('>')).optional(),
      ).map3(
        (open, nodes, close) =>
            close?.let((close) => _Group(open, nodes, close)) ??
            _Nodes([open, ...nodes]),
      );

  /// An annotation, such as `@p.A<int>.named(1)`. In `@a (int, int) x`, the `(`
  /// starts a record type.
  Parser<_Node> annotation() {
    Parser<List<_Node>> part(Parser<_Node> node) => seq2(
      _list(ref0(comment)),
      node,
    ).map2((comments, node) => [...comments, node]);
    final memberName = seq2(
      part(_token(.symbol, char('.'))),
      part(ref0(name)),
    ).map2((dot, name) => [...dot, ...name]);
    return seq6(
      _token(.symbol, char('@')),
      part(ref0(name)),
      memberName.star(),
      part(ref0(types)).optional(),
      memberName.optional(),
      ref2(group, '(', ')').optional(),
    ).map6(
      (at, name, members, types, constructor, arguments) => _Annotation(at, [
        ...name,
        ...members.flattened,
        ...?types,
        ...?constructor,
        ?arguments,
      ]),
    );
  }

  Parser<Token> symbol() => _token(
    .symbol,
    [
      // No longer symbol starts with one of these.
      pattern(',;:'),
      for (final symbol in _symbols) string(symbol),
      pattern('^()[]{}\'"').skip(before: string('/*').not()),
    ].toChoiceParser(),
  );

  /// A bracket or a quote without its other end, or a comment without a `*/` and
  /// the rest of the file with it.
  Parser<_Node> unpaired() => _token(
    .symbol,
    [string('/*') & any().star(), any()].toChoiceParser().flatten(),
  ).map(_Unpaired.new);

  static Parser<Token> _token(TokenKind kind, Parser<String> parser) =>
      parser.token().map((token) => Token._(kind, token.start, token.value));

  /// The symbols with several characters, the longest first. `>>` is two `>`,
  /// as at the end of `List<List<int>>`.
  static const _symbols = [
    ...['>>>=', '...?', '>>=', '<<=', '??=', '~/=', '?..', '...', '&&='],
    ...['||=', '..', '?.', '??', '=>', '==', '!=', '<=', '>=', '<<', '&&'],
    ...['||', '++', '--', '+=', '-=', '*=', '/=', '%=', '&=', '|=', '^=', '~/'],
  ];
}

/// Links the tokens of a file to each other.
final class _Linker {
  final _tokens = <Token>[];
  var _comments = <CommentAt>[];
  var _isBalanced = true;

  DartTokens link(List<_Node> nodes) {
    _addAll(nodes, null);
    return ._(_tokens, _comments, isBalanced: _isBalanced);
  }

  void _addAll(List<_Node> nodes, Token? opener) {
    for (final node in nodes) {
      switch (node) {
        case Token():
          _add(node, opener);
        case _Unpaired(:final token):
          _isBalanced = false;
          _add(token, opener);
        case _Comment(:final comment):
          _comments.add(comment);
        case _Nodes(:final nodes):
          _addAll(nodes, opener);
        case _Group(:final open, :final nodes, :final close):
          open.partner = close;
          close.partner = open;
          open.isOpening = close.isClosing = open.lexeme != '<';
          _add(open, opener);
          _addAll(nodes, open.isOpening ? open : opener);
          _add(close, opener);
        case _Annotation(:final at, :final nodes):
          _add(at, opener);
          _addAll(nodes, opener);
          at.partner = _tokens.last;
      }
    }
  }

  void _add(Token token, Token? opener) {
    token
      ..opener = opener
      ..comments = _comments
      ..previous = _tokens.lastOrNull;
    _tokens.lastOrNull?.next = token;
    _tokens.add(token);
    _comments = [];
  }
}
