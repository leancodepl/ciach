/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 *   plugins:
 *     - lean-ai-provenance
 *   skills:
 *     - mark-ai-provenance
 */

/// The parameters of a function, method or constructor, and whether its body
/// reads them.
library;

import 'package:ciach/src/lsp/outline.dart';
import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/source/dart_tokens.dart';
import 'package:ciach/src/source/declaration_tokens.dart';
import 'package:ciach/src/source/list_entries.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location, Range;

/// What a parameter does with its value.
enum ParameterKind {
  /// Only the function itself can use the value.
  plain,

  /// The value sets a field, as `this.x` and the declaring parameter
  /// `final int x` of a primary constructor do.
  field,

  /// The value goes to the constructor of the superclass, as for `super.x`.
  superParameter,
}

/// A parameter in a parameter list.
final class Parameter {
  const Parameter(
    this.name, {
    required this.entry,
    required this.index,
    required this.kind,
    required this.isNamed,
    required this.isOptional,
    required this.startLine,
  });

  /// The token of the name.
  final SemanticToken name;

  /// All of the parameter, with its annotations and its default value.
  final TokenRange entry;

  /// The index in the parameter list.
  final int index;

  final ParameterKind kind;

  /// Whether this is in `{…}`.
  final bool isNamed;

  /// Whether a call can leave this out.
  final bool isOptional;

  /// The zero-based line on which this starts, with its doc comment and
  /// annotations.
  final int startLine;

  /// The name that a call passes a named parameter by: `color` for
  /// `{this._color}` too.
  String get label =>
      name.text.startsWith('_') ? name.text.substring(1) : name.text;
}

/// A parameter list and the parameters in it.
typedef ParameterList = ({ListEntries list, List<Parameter> parameters});

extension Parameters on SourceIndex {
  /// Returns the parameter list that [function] in [path] declares itself, not
  /// that of a closure or a function type in it. Returns `null` when it has
  /// none, or when the syntax or the tokens of [path] are unknown.
  ParameterList? parameterListOf(String path, Outline function) {
    final open = _parametersOf(path, function);
    if (open == null || semanticTokens(path) == null) {
      return null;
    }
    final list = parameterEntriesOf(path, open);
    final isPrimary = _isPrimaryConstructor(function, open);
    return (
      list: list,
      parameters: [
        for (final (i, entry) in list.entries.indexed)
          if (_parameterIn(entry) case (:final tokens, :final name))
            if (semanticTokenOf(path, name) case final token?)
              .new(
                token,
                entry: entry,
                index: i,
                kind: switch (name.previous) {
                  Token(lexeme: '.', previous: Token(lexeme: 'super')) =>
                    .superParameter,
                  Token(lexeme: '.') => .field,
                  _
                      when isPrimary &&
                          tokens.any(
                            (token) => token.isAny(const {'var', 'final'}),
                          ) =>
                    .field,
                  _ => .plain,
                },
                isNamed: name.opener?.lexeme == '{',
                isOptional:
                    entry.first.opener != open &&
                    tokens.none((token) => token.lexeme == 'required'),
                startLine: list.rangeOf(entry).start.line,
              ),
      ],
    );
  }

  /// Returns the tokens and the name of the parameter [entry], or `null` when
  /// it has no name, as `int Function()` has none.
  static ({List<Token> tokens, Token name})? _parameterIn(TokenRange entry) {
    final parameter = TokenRange(
      afterMetadata(entry.first),
      entry.last,
    ).tokens.takeWhile((token) => token.lexeme != '=').toList();
    var last = parameter.last;
    // `int f(int)`, `int f(int)?` and `T f<T>(T)` declare a parameter `f` that
    // is a function.
    if (last.lexeme == '?') {
      last = last.previous!.partner ?? last;
    }
    if (last.lexeme == '(') {
      last = last.previous!;
    }
    if (last.lexeme == '>') {
      last = last.partner!.previous!;
    }
    return last.isWord && last.lexeme != 'Function'
        ? (tokens: parameter, name: last)
        : null;
  }

  /// Whether [function] in [path] runs code that could read its parameters: it
  /// has a body, or it is a constructor, whose initializers can read them. A
  /// redirecting factory and an `external` constructor run none.
  bool canReadParameters(String path, Outline function) {
    final open = _parametersOf(path, function);
    if (open == null) {
      return false;
    }
    if (_isPrimaryConstructor(function, open)) {
      return true;
    }
    final declaration = declarationOf(path, open);
    return !declaration.hasInHeader('external') &&
        !declaration.isRedirectingFactory &&
        (function.element.kind == .constructor ||
            declaration.headerEnd?.lexeme != ';');
  }

  /// Whether [function], whose parameter list starts with [open], is a primary
  /// constructor.
  static bool _isPrimaryConstructor(Outline function, Token open) =>
      function.element.kind == .constructor && isInTypeHeader(open);

  /// The `(` of the parameter list that [function] in [path] declares.
  Token? _parametersOf(String path, Outline function) {
    final name = tokenAt(path, function.nameStart);
    if (name == null) {
      return null;
    }
    // `operator <(…)` has an operator in place of a name.
    var token = name.lexeme == 'operator' ? name.next?.sibling : name.sibling;
    while (token != null &&
        token.lexeme != '(' &&
        !token.isAny(const {'=>', '{', ';'})) {
      token = token.lexeme == '<' ? token.partner?.next : token.sibling;
    }
    return token?.lexeme == '(' ? token : null;
  }

  /// Whether [scope] in [path] reads [parameter] after declaring it. A
  /// closure parameter of the same name counts as a read, so a parameter that
  /// one shadows is never reported.
  bool isRead(String path, Range scope, SemanticToken parameter) =>
      readsOf(path, scope, parameter)?.isNotEmpty ?? true;

  /// Returns the reads of [parameter] that [isRead] finds, or `null` when the
  /// tokens of [path] are unknown.
  Iterable<SemanticToken>? readsOf(
    String path,
    Range scope,
    SemanticToken parameter,
  ) => semanticTokens(path)
      ?.between(parameter.start, scope.end)
      .where(
        (t) =>
            t.type == 'parameter' &&
            t.text == parameter.text &&
            t.modifiers.none(const {'declaration', 'label'}.contains),
      );

  /// Whether the [read] of a parameter in [path] is an argument of a
  /// `super(…)` call, as in `super(key: key)`, which passes the value on as
  /// `super.key` does. Also true when the syntax of [path] is unknown.
  bool isPassedToSuper(String path, SemanticToken read) {
    final value = tokenAt(path, read.start);
    if (value == null) {
      return true;
    }
    final call = argumentListOf(value);
    return switch (call?.previous) {
      Token(lexeme: 'super') => true,
      Token(previous: Token(lexeme: '.', previous: Token(:final lexeme))) =>
        lexeme == 'super' && isConstructorInitializer(path, call!),
      _ => false,
    };
  }

  /// Returns the `(` of the argument list in which [value] is an argument by
  /// itself, as in `f(value)` and `f(x: value)`, or `null` when it is only a
  /// part of one.
  static Token? argumentListOf(Token value) {
    final hasLabel = value.previous?.lexeme == ':';
    final start = hasLabel ? value.previous!.previous! : value;
    final open = value.opener;
    return open?.lexeme == '(' &&
            start.previous!.isAny(const {'(', ','}) &&
            value.next!.isAny(const {')', ','})
        ? open
        : null;
  }

  /// Whether [loc] is the name of a `super.x` parameter, also when the syntax
  /// of its file is unknown.
  bool isSuperParameter(Location loc) {
    final name = tokenAtRef(loc);
    if (name == null) {
      return hasUnknownSyntax(loc);
    }
    if (name.previous?.lexeme != '.' ||
        name.previous?.previous?.lexeme != 'super') {
      return false;
    }
    final opener = name.opener;
    final list = opener?.lexeme == '(' ? opener : opener?.opener;
    return list != null &&
        list.lexeme == '(' &&
        list.opener?.opener == null &&
        declarationOf(SourceIndex.pathOf(loc.uri), list).header.contains(list);
  }

  /// Whether [token] in [path] is in the initializers of a constructor, not in
  /// brackets there.
  bool isConstructorInitializer(String path, Token token) =>
      token.opener?.opener == null &&
      declarationOf(path, token).headerEnd?.let(
            (end) => end.lexeme == ':' && end.offset < token.offset,
          ) ==
          true;
}
