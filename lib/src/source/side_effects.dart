/*
 * AI-Provenance:
 *   harness: Claude Code
 */

import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/source/declarator_cuts.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Position, Range, SelectionRange;

/// Tells which expressions can be deleted without a change to what the program
/// does.
extension SideEffects on SourceIndex {
  /// Whether evaluating the [expression] in [path] certainly has no side
  /// effect. That is true for:
  ///
  /// - a literal, such as `1`, `-1`, `'a'` or `null`
  /// - an enum value, a type or a parameter
  /// - a function literal, or a function that isn't called, such as `print`
  /// - a constant expression, such as `const Duration(seconds: 1)`
  /// - a collection or a record of these, except parameters and function
  ///   literals, such as `<int>[1, 2]`
  ///
  /// A set calls `hashCode` on its elements and a map on its keys, so a
  /// parameter or an object such as `const A()` there can run code. Reading a
  /// variable or a getter can run code too, and the server doesn't tell a
  /// constant from them. Needs the selection ranges at [effectProbesIn] of
  /// [expression].
  bool hasNoSideEffect(String path, Range expression) {
    final tokens = semanticTokens(path)
        ?.between(expression.start, expression.end)
        .whereNot((token) => token.isComment)
        .toList();
    return switch (tokens) {
      null => false,
      [final token] when token.type == 'parameter' =>
        token.modifiers.isEmpty && _codeAt(path, expression) == token.text,
      _ =>
        _isFunctionLiteral(path, expression) ||
            (_shapeOf(path, expression, tokens)?.let(_isValue) ?? false),
    };
  }

  /// Whether the [expression] in [path] is a function literal, such as
  /// `(x) => x` or `() {}`: its first node is a parameter list, directly in a
  /// node that spans the expression.
  bool _isFunctionLiteral(String path, Range expression) {
    final start = _codeStart(path, expression);
    final parameters = start?.let((start) => selectionRangeAt(path, start));
    return parameters != null &&
        parameters.parent?.range == .new(start: start!, end: expression.end) &&
        _functionBody.hasMatch(
          _codeAt(
                path,
                .new(start: parameters.range.end, end: expression.end),
              ) ??
              '',
        );
  }

  /// The start of a function body, without whitespace. The server sends no
  /// tokens for `=>` and `{`, so this reads the text.
  static final _functionBody = RegExp(r'^(async\*?|sync\*)?(=>|\{)');

  /// Returns the position of the first code in [range] of [path].
  Position? _codeStart(String path, Range range) => _firstIn(
    path,
    range,
    RegExp(r'\S'),
  )?.let((offset) => positionOf(path, offset));

  /// Returns the offset of the first [pattern] in the code in [range] of
  /// [path], outside comments.
  int? _firstIn(String path, Range range, Pattern pattern) =>
      offsetsOf(path, range)?.let(
        (at) => codeWithoutComments(
          path,
        ).substring(0, at.end).indexOfOrNull(pattern, at.start),
      );

  /// Returns the range of the initializer of [variable] when creating an object
  /// runs it and it may be more than a constant, and `null` otherwise.
  ///
  /// The initializer of a top-level variable, a static field or a `late` field
  /// runs only when code reads the variable. In an enum or a class with a
  /// `const` constructor, every other initializer is a constant expression. The
  /// selection range at the name of [variable] must already be cached.
  Range? initializerRunOnCreation(DeclaratorAt variable) {
    final (:path, :name) = variable;
    final tokens = semanticTokens(path);
    final token = tokens?.startingAt(name);
    return switch (selectionRangeAt(path, name)) {
      SelectionRange(
        :final range,
        parent: SelectionRange(range: final statement),
      )
          when token != null &&
              token.modifiers.contains('instance') &&
              tokens!
                  .between(statement.start, statement.end)
                  .takeWhile((t) => !t.isDeclaration)
                  .none((t) => t.isKeywordNamed('late')) =>
        valueAfter(
          path,
          token,
          '=',
          range.end,
        )?.let((value) => _hasConstantInitializers(path, name) ? null : value),
      _ => null,
    };
  }

  /// Whether the type around [member] in [path] is an enum or a class with a
  /// `const` constructor that isn't a `factory`.
  bool _hasConstantInitializers(String path, Position member) {
    var type = selectionRangeAt(path, member);
    // The outermost node is the type. The server sends none for the file.
    while (type?.parent != null) {
      type = type!.parent;
    }
    final tokens = semanticTokens(path);
    if (type == null || tokens == null) {
      return false;
    }
    return tokens
        .between(type.range.start, type.range.end)
        .any(
          (token) =>
              token.isKeywordNamed('enum') ||
              // `A` or `new` in `const A();` and `const new();`, or `A` in
              // `class const A();`.
              token.isDeclaration &&
                  const {'class', 'keyword'}.contains(token.type) &&
                  (tokens
                          .lastNonCommentBefore(token.start)
                          ?.isKeywordNamed('const') ??
                      false),
        );
  }

  /// Returns the range from the first [mark] after [name] in [path] to [end],
  /// such as ` 1` for `tag: 1` and `:`, or `null` when there is no [mark].
  Range? valueAfter(
    String path,
    SemanticToken name,
    String mark,
    Position end,
  ) => _firstIn(
    path,
    .new(start: name.range.end, end: end),
    mark,
  )?.let((at) => .new(start: positionOf(path, at + mark.length), end: end));

  /// Returns the positions in the [expression] in [path] where
  /// [hasNoSideEffect] needs a selection range: a `(` at its start and each
  /// `const`.
  Iterable<({String path, Position position})> effectProbesIn(
    String path,
    Range expression,
  ) => [
    // A function literal starts with its parameter list.
    if (_codeStart(path, expression) case final start?
        when offsetOf(path, start)?.let((at) => content(path)[at]) == '(')
      (path: path, position: start),
    if (semanticTokens(path) case final tokens?)
      for (final token in tokens.between(expression.start, expression.end))
        if (token.isKeywordNamed('const')) (path: path, position: token.start),
  ];

  /// Returns the code of [expression] in [path] with a letter in place of each
  /// of its [tokens], or `null` when it holds another kind of token:
  ///
  /// - `n` for a number and `s` for a string
  /// - `e` for an enum value or a function
  /// - `T` for a type and `F` for the keyword `Function`
  /// - `p` for an import prefix
  /// - `l` for the name of a record field, which has the same kind of token as
  ///   a parameter
  /// - `c` for a constant expression that starts with `const`
  /// - `v` for another value
  ///
  /// For example, `<int>[-1, const A()]` gives `<T>[-n,c]`.
  String? _shapeOf(String path, Range expression, List<SemanticToken> tokens) {
    final shape = StringBuffer();
    var from = expression.start;
    for (final token in tokens) {
      // A constant expression counts as one value, with the tokens inside it.
      if (token.start.isBefore(from)) {
        continue;
      }
      final letter = switch (token) {
        SemanticToken(type: 'parameter') => 'l',
        SemanticToken(type: 'number') => 'n',
        SemanticToken(type: 'string') => 's',
        SemanticToken(type: 'enumMember' || 'function') => 'e',
        SemanticToken(type: 'method', :final modifiers)
            when modifiers.contains('static') ||
                modifiers.contains('constructor') =>
          'e',
        SemanticToken(type: 'class' || 'enum' || 'type' || 'typeParameter') ||
        SemanticToken(isKeyword: true, text: 'void') => 'T',
        SemanticToken(isKeyword: true, text: 'Function') => 'F',
        SemanticToken(isImportPrefix: true) => 'p',
        SemanticToken(isKeyword: true, text: 'const') => 'c',
        SemanticToken(type: 'boolean') ||
        SemanticToken(isKeyword: true, text: 'null') => 'v',
        _ => null,
      };
      final before = _codeAt(path, .new(start: from, end: token.start));
      final end = token.isKeywordNamed('const')
          ? _endOfConstant(path, token)
          : token.range.end;
      if (letter == null || before == null || end == null) {
        return null;
      }
      shape
        ..write(before)
        ..write(letter);
      from = end;
    }
    return _codeAt(
      path,
      .new(start: from, end: expression.end),
    )?.let((rest) => '$shape$rest');
  }

  /// Returns the code at [range] in [path] without comments and whitespace.
  String? _codeAt(String path, Range range) => offsetsOf(path, range)?.let(
    (at) => codeWithoutComments(
      path,
    ).substring(at.start, at.end).replaceAll(RegExp(r'\s'), ''),
  );

  /// Returns the end of the constant creation or literal that starts with the
  /// `const` at [keyword] in [path], such as `const Duration(seconds: 1)`. The
  /// call in `const Logger().next()` starts at the `const` too, so only the
  /// smallest node that holds more than the keyword counts.
  Position? _endOfConstant(String path, SemanticToken keyword) {
    final node = nodePast(path, keyword.range)?.range;
    return node?.start == keyword.start ? node?.end : null;
  }

  /// What to replace in a shape that [_shapeOf] returns, not in Dart source, to
  /// reduce it to `v` for a value, `T` for a type, or `c` for a value whose
  /// `hashCode` can run code. Each pattern matches only the innermost types or
  /// collections, so `T<T<T>>` first becomes `T<T>`.
  static final _reductions = {
    RegExp(r'p\.'): '',
    // An extension can declare an operator, so only the `-` of a negative
    // number is allowed.
    RegExp(r'-?n|s+|(T?\.)?e'): 'v',
    // A nullable type, such as `T?`, but not a condition, such as `v?v:v`.
    RegExp(r'T\?(?=[,>)F])'): 'T',
    // A generic type, such as `T<T,T>`, but not the call in `T<T>()`.
    RegExp(r'T<T(,T)*,?>(?=[?,>)\]}F:]|$)'): 'T',
    // A function type, such as `T Function(T)`.
    RegExp(r'T?F\((T(,T)*,?)?\)'): 'T',
    // The type arguments of a collection.
    RegExp(r'<T(,T)*,?>(?=[\[{])'): '',
    // A record or a value in parentheses, such as `(1, a: 2)`, but not the
    // arguments in `T(v,v)`. The `hashCode` of a record calls those of its
    // fields.
    RegExp(r'(?<=^|[\[{(,:])\((l:)?[vT](,(l:)?[vT])*,?\)'): 'v',
    RegExp(r'(?<=^|[\[{(,:])\((l:)?[cvT](,(l:)?[cvT])*,?\)'): 'c',
    RegExp(r'\[([cvT](,[cvT])*,?)?\]'): 'v',
    // A set or a map.
    RegExp(r'\{([vT](:[cvT])?(,[vT](:[cvT])?)*,?)?\}'): 'v',
  };

  /// Whether [shape] is that of a value, a type or a collection of them.
  static bool _isValue(String shape) {
    var before = shape;
    while (true) {
      final after = _reductions.entries.fold(
        before,
        (rest, entry) => rest.replaceAll(entry.key, entry.value),
      );
      if (after == before) {
        return const {'c', 'v', 'T'}.contains(after);
      }
      before = after;
    }
  }
}
