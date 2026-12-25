/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

/// The declarations in the tokens of a file, and the lists in them.
library;

import 'package:ciach/src/source/dart_tokens.dart';
import 'package:collection/collection.dart';

/// Neighboring tokens with the same bracket around them, such as an argument.
final class TokenRange {
  const TokenRange(this.first, this.last);

  final Token first;
  final Token last;

  /// The tokens from [first] to [last], without those in brackets.
  Iterable<Token> get tokens =>
      first.siblings.takeWhile((token) => token.offset <= last.offset);
}

/// The name of [argument], such as `tag` for `tag: 1`, or `null` for a positional
/// argument.
Token? labelOf(TokenRange argument) => switch (argument.first) {
  Token(isWord: true, next: Token(lexeme: ':')) && final label => label,
  _ => null,
};

/// Returns the parts of a list that starts at [first] and ends before [end], or
/// at the end of the brackets around it: `a` and `b<c, d>` for `a, b<c, d>`.
///
/// In a list of expressions, `a < b, c > d` is two comparisons rather than a
/// type `a<b, c>`. [areExpressions] tells the two apart as the Dart
/// specification does, by the token after the `>`.
Iterable<TokenRange> splitAtCommas(
  Token? first, {
  Token? end,
  bool areExpressions = false,
}) sync* {
  Token? start;
  Token? last;
  for (
    var token = first;
    token != null && token != end;
    token = token.sibling
  ) {
    if (token.lexeme == ',') {
      if (start != null) {
        yield .new(start, last!);
      }
      start = null;
      continue;
    }
    start ??= token;
    if (token.lexeme == '<' && (!areExpressions || _areTypeArguments(token))) {
      token = token.partner ?? token;
    }
    last = token.isOpening ? token.partner : token;
  }
  if (start != null) {
    yield .new(start, last!);
  }
}

bool _areTypeArguments(Token open) {
  final before = open.previousSibling;
  final after = open.partner?.next;
  return before == null ||
      before.lexeme == ',' ||
      before.lexeme == ':' ||
      after == null ||
      !after.isWord && after.kind == .symbol && after.lexeme != '-' ||
      after.isAny(const {'is', 'as'});
}

/// The tokens of a declaration, or of a statement that declares variables, in a
/// file or in the body of a type.
final class DeclarationTokens {
  const DeclarationTokens._(this.range);

  final TokenRange range;

  /// The tokens before the value, the body and the constructor initializers,
  /// without annotations and type arguments: `external`, `static`, `int` and
  /// `x` for `external static int x;`.
  Iterable<Token> get header => _upTo(headerEnd);

  /// The `=`, `=>`, `:`, `{` or `;` that ends the header.
  Token? get headerEnd => _afterMetadata.siblings
      .takeWhile((token) => token.offset <= range.last.offset)
      .firstWhereOrNull(_endsHeader);

  /// The variables that this declares, each with its name and the end of its
  /// value: `a` and `b = 2` in `int a, b = 2;`.
  Iterable<({Token name, int end})> get variables =>
      splitAtCommas(_afterMetadata, end: range.last).map((variable) {
        final name =
            variable.tokens
                .firstWhereOrNull((token) => token.lexeme == '=')
                ?.previous ??
            variable.last;
        return (name: name, end: variable.last.end);
      });

  /// Whether this is a constructor such as `factory Shape() = Circle;`.
  bool get isRedirectingFactory =>
      headerEnd?.lexeme == '=' && hasInHeader('factory');

  bool hasInHeader(String keyword) =>
      header.any((token) => token.lexeme == keyword);

  /// The `extends`, `with`, `implements` and `on` clauses of a type.
  Iterable<TypeClause> get clauses sync* {
    final body = _afterMetadata.siblings.firstWhereOrNull(
      (token) => token.isAny(const {'{', ';'}),
    );
    final keywords = _upTo(body)
        .where(
          (token) => token.isAny(const {'extends', 'with', 'implements', 'on'}),
        )
        .toList();
    for (final (i, keyword) in keywords.indexed) {
      final types = splitAtCommas(
        keyword.sibling,
        end: keywords.elementAtOrNull(i + 1) ?? body,
      ).toList();
      if (types.isNotEmpty) {
        yield (keyword: keyword, types: types);
      }
    }
  }

  Iterable<Token> _upTo(Token? end) sync* {
    for (
      Token? token = _afterMetadata;
      token != null && token != end && token.offset <= range.last.offset;
      token = token.lexeme == '<' && token.partner != null
          ? token.partner!.sibling
          : token.sibling
    ) {
      if (token.lexeme != '<' || token.partner == null) {
        yield token;
      }
    }
  }

  Token get _afterMetadata => afterMetadata(range.first);

  static bool _endsHeader(Token token) =>
      token.isAny(const {'=>', ':', '{', ';'}) ||
      token.lexeme == '=' && !_isIndexOperator(token);

  /// Whether [token] is the `=` of `operator []=`.
  static bool _isIndexOperator(Token token) =>
      token.previous?.partner?.previous?.lexeme == 'operator';

  /// Returns the declarations from [first] to the end of the brackets around
  /// it.
  static Iterable<DeclarationTokens> from(Token? first) sync* {
    var start = first;
    while (start != null) {
      final last = _lastOf(start);
      yield ._(.new(start, last));
      start = last.sibling;
    }
  }

  static Token _lastOf(Token first) {
    var last = first;
    var hasInitializers = false;
    for (final token in first.siblings) {
      if (token.lexeme == ';') {
        return token;
      }
      if (token.lexeme == '{' &&
          (!hasInitializers || _endsExpression(token.previous!))) {
        return token.partner ?? token;
      }
      hasInitializers |= token.lexeme == ':';
      if (!hasInitializers && _endsHeader(token)) {
        return token.siblings.firstWhereOrNull((t) => t.lexeme == ';') ??
            token.siblings.last;
      }
      last = token.isOpening ? token.partner ?? token : token;
    }
    return last;
  }

  /// Whether an expression can end with [token], so that a `{` after it starts
  /// a body rather than a set or a map.
  static bool _endsExpression(Token token) =>
      token.isClosing ||
      token.kind != .symbol && !token.isAny(const {'const', 'return'});
}

/// The keyword of a clause such as `with A, B<int>`, and the types in it.
typedef TypeClause = ({Token keyword, List<TokenRange> types});

/// Whether [token] is in the header of a type or in a top-level declaration, not
/// in the body of a type.
bool isInTypeHeader(Token token) {
  var outer = token;
  while (outer.opener != null) {
    outer = outer.opener!;
  }
  return outer.lexeme != '{' || outer == token;
}

/// Returns the first token after the annotations that start at [first].
Token afterMetadata(Token first) {
  var token = first;
  while (token.lexeme == '@') {
    var last = token.next;
    while (last?.next?.lexeme == '.') {
      last = last?.next?.next;
    }
    var next = last?.next;
    if (next?.lexeme == '<') {
      next = next?.afterTypeArguments;
    }
    // In `@a (int, int) x`, the `(` starts a record type.
    if (next != null &&
        next.lexeme == '(' &&
        next.offset == next.previous!.end) {
      next = next.partner?.next;
    }
    if (next == null) {
      return token;
    }
    token = next;
  }
  return token;
}

/// The token of the name in the type that starts at [first]: `Base` for
/// `p.Base<int>`.
Token typeNameOf(Token first) => switch (first.next) {
  Token(lexeme: '.', next: final name?) => name,
  _ => first,
};
