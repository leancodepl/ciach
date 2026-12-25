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
import 'package:collection/collection.dart';

enum TokenKind {
  /// An identifier or a keyword.
  word,
  number,

  /// A string literal, or a part of one that has an interpolation.
  string,
  symbol,
}

/// A comment and the offset at which it starts.
typedef CommentAt = ({int offset, String text});

/// A token of Dart code. Comments aren't tokens; the token after them has them.
final class Token {
  Token._(this.kind, this.offset, this._text, this.comments, this.opener);

  final TokenKind kind;
  final int offset;
  final String _text;

  /// The comments between the previous token and this one.
  final List<CommentAt> comments;

  /// The bracket around this token: `(`, `[`, `{` or the `${` of a string. The
  /// closing bracket has the same one as its opening bracket.
  final Token? opener;

  Token? previous;
  Token? next;

  /// The closing bracket of an opening one, and the opening bracket of a
  /// closing one. A `<` and a `>` have one when the text between them can be a
  /// list of types.
  Token? partner;

  /// The word, number or symbol, or an empty string for a string literal, whose
  /// text can look like any of them.
  String get lexeme => kind == .string ? '' : _text;

  int get end => offset + _text.length;

  bool get isWord => kind == .word;

  bool isAny(Set<String> lexemes) => lexemes.contains(lexeme);

  bool get isOpening => isAny(const {'(', '[', '{', r'${'});

  bool get isClosing => isAny(const {')', ']', '}'});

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
  String? get stringValue {
    if (kind != .string) {
      return null;
    }
    final isRaw = _text.startsWith('r');
    final quoted = isRaw ? _text.substring(1) : _text;
    final quote = _quoteAt(quoted, 0);
    return quote == null ||
            quoted.length < 2 * quote.length ||
            !quoted.endsWith(quote) ||
            !isRaw && quoted.contains(r'\')
        ? null
        : quoted.substring(quote.length, quoted.length - quote.length);
  }

  @override
  String toString() => '$_text@$offset';
}

/// The quotes that start a string at [offset] in [text].
String? _quoteAt(String text, int offset) => const [
  "'''",
  '"""',
  "'",
  '"',
].firstWhereOrNull((quote) => text.startsWith(quote, offset));

/// The tokens of a Dart file.
final class DartTokens {
  DartTokens._(this.all, this.trailingComments, {required this.isBalanced});

  /// Reads the tokens of [content] from [start] to [end]. Their offsets index
  /// [content].
  factory DartTokens.of(String content, {int start = 0, int? end}) =>
      _Tokenizer(content, start, end ?? content.length).read();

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
  int _indexFrom(int offset) {
    var low = 0;
    var high = all.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (all[middle].offset < offset) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return low;
  }
}

/// The symbols with several characters, the longest first. `>>` is two `>`, as
/// at the end of `List<List<int>>`.
const _symbols = [
  ...['>>>=', '...?', '>>=', '<<=', '??=', '~/=', '?..', '...', '&&=', '||='],
  ...['..', '?.', '??', '=>', '==', '!=', '<=', '>=', '<<', '&&', '||', '++'],
  ...['--', '+=', '-=', '*=', '/=', '%=', '&=', '|=', '^=', '~/', r'${'],
];

final _space = RegExp(r'\s+');
final _word = RegExp(r'[\w$]+');
final _wordInString = RegExp(r'\w+');
final _number = RegExp(
  r'0[xX][\da-fA-F_]+|(?:\d[\d_]*)?(?:\.\d[\d_]*)?(?:[eE][+-]?\d[\d_]*)?',
);

/// Splits Dart source into tokens.
final class _Tokenizer {
  _Tokenizer(this._content, this._offset, this._end);

  final String _content;
  final int _end;
  int _offset;

  final _tokens = <Token>[];
  var _comments = <CommentAt>[];
  var _isBalanced = true;

  /// The brackets that are open, each with the `<` in it that can still start
  /// a list of types.
  final _open = <({Token? bracket, List<Token> angles})>[
    (bracket: null, angles: []),
  ];

  DartTokens read() {
    if (_content.startsWith('#!', _offset)) {
      _offset = _lineEnd();
    }
    _readCode();
    return ._(
      _tokens,
      _comments,
      isBalanced: _isBalanced && _open.length == 1 && _offset >= _end,
    );
  }

  /// Reads tokens up to the end, or up to the `}` that ends an interpolation.
  void _readCode() {
    final depth = _open.length;
    while (_offset < _end) {
      if (_match(_space) case final space?) {
        _offset += space.length;
      } else if (_content.startsWith('//', _offset)) {
        _readComment(_lineEnd());
      } else if (_content.startsWith('/*', _offset)) {
        _readComment(_blockCommentEnd());
      } else if (_stringStart() case final start?) {
        _readString(isRaw: start.isRaw, quote: start.quote);
      } else if (_isNumberStart()) {
        _add(.number, _match(_number)!);
      } else if (_match(_word) case final word?) {
        _add(.word, word);
      } else {
        _addSymbol(
          _symbols.firstWhereOrNull(
                (symbol) => _content.startsWith(symbol, _offset),
              ) ??
              _content[_offset],
        );
        if (_open.length < depth) {
          return;
        }
      }
    }
  }

  String? _match(RegExp pattern) =>
      switch (pattern.matchAsPrefix(_content, _offset)?.group(0)) {
        final text? when text.isNotEmpty => text,
        _ => null,
      };

  bool _isDigitAt(int offset) =>
      offset < _end &&
      _content.codeUnitAt(offset) >= 0x30 &&
      _content.codeUnitAt(offset) <= 0x39;

  bool _isNumberStart() =>
      _isDigitAt(_offset) ||
      _content[_offset] == '.' && _isDigitAt(_offset + 1);

  ({bool isRaw, String quote})? _stringStart() {
    final isRaw = _content[_offset] == 'r';
    return _quoteAt(
      _content,
      isRaw ? _offset + 1 : _offset,
    )?.let((quote) => (isRaw: isRaw, quote: quote));
  }

  /// Where the line ends, before its line break.
  int _lineEnd() {
    final lineFeed = _content.indexOf('\n', _offset);
    final end = lineFeed == -1 || lineFeed > _end ? _end : lineFeed;
    return end > _offset && _content[end - 1] == '\r' ? end - 1 : end;
  }

  /// Where the block comment ends that starts here. Block comments nest.
  int _blockCommentEnd() {
    var depth = 0;
    for (var i = _offset; i < _end - 1; i++) {
      if (_content.startsWith('/*', i)) {
        depth++;
        i++;
      } else if (_content.startsWith('*/', i)) {
        depth--;
        i++;
        if (depth == 0) {
          return i + 1;
        }
      }
    }
    _isBalanced = false;
    return _end;
  }

  void _readComment(int end) {
    _comments.add((offset: _offset, text: _content.substring(_offset, end)));
    _offset = end;
  }

  /// Reads a string and the code in its interpolations. Each part of its text
  /// is a token.
  void _readString({required bool isRaw, required String quote}) {
    var start = _offset;
    _offset += (isRaw ? 1 : 0) + quote.length;
    void addText() {
      final text = _content.substring(start, _offset);
      _offset = start;
      _add(.string, text);
    }

    while (_offset < _end) {
      if (_content.startsWith(quote, _offset)) {
        _offset += quote.length;
        return addText();
      }
      if (!isRaw && _content[_offset] == r'\') {
        _offset += 2;
      } else if (!isRaw && _content.startsWith(r'${', _offset)) {
        addText();
        _addSymbol(r'${');
        _readCode();
        start = _offset;
      } else if (!isRaw && _content[_offset] == r'$') {
        _offset++;
        addText();
        if (_match(_wordInString) case final word?) {
          _add(.word, word);
        }
        start = _offset;
      } else {
        _offset++;
      }
    }
    _isBalanced = false;
    _offset = _end;
    addText();
  }

  Token _add(TokenKind kind, String lexeme) {
    final token = Token._(kind, _offset, lexeme, _comments, _open.last.bracket);
    _comments = [];
    if (_tokens.lastOrNull case final previous?) {
      token.previous = previous;
      previous.next = token;
    }
    _tokens.add(token);
    _offset += lexeme.length;
    if (kind == .number || kind == .string) {
      _open.last.angles.clear();
    }
    return token;
  }

  void _addSymbol(String symbol) {
    final angles = _open.last.angles;
    switch (symbol) {
      case '(' || '[' || '{' || r'${':
        if (symbol != '(') {
          angles.clear();
        }
        _open.add((bracket: _add(.symbol, symbol), angles: []));
      case ')' || ']' || '}':
        final opener = _open.last.bracket;
        if (opener == null || !_closes(symbol, opener.lexeme)) {
          _isBalanced = false;
          _add(.symbol, symbol);
          return;
        }
        _open.removeLast();
        _pair(opener, _add(.symbol, symbol));
      case '<':
        angles.add(_add(.symbol, symbol));
      // The `>=` of `typedef A<T>=B<T>;` ends a list of types.
      case '>' || '>=' when angles.isNotEmpty:
        _pair(angles.removeLast(), _add(.symbol, '>'));
      case ',' || '.' || '?' || '@':
        _add(.symbol, symbol);
      default:
        angles.clear();
        _add(.symbol, symbol);
    }
  }

  static bool _closes(String symbol, String opener) => switch (opener) {
    '(' => symbol == ')',
    '[' => symbol == ']',
    _ => symbol == '}',
  };

  static void _pair(Token opening, Token closing) {
    opening.partner = closing;
    closing.partner = opening;
  }
}
