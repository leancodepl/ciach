/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/source/dart_tokens.dart';
import 'package:ciach/src/source/declaration_tokens.dart';
import 'package:ciach/src/source/declarator_cuts.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Range;

/// Tells which expressions can be deleted without a change to what the program
/// does.
extension SideEffects on SourceIndex {
  /// Whether evaluating the [argument] of a call in [path] certainly has no
  /// side effect. That is true for:
  ///
  /// - a literal, such as `1`, `-1`, `'a'` or `null`
  /// - an enum value, a type or a parameter
  /// - a function literal, or a function that isn't called, such as `print`
  /// - a constant expression, such as `const Duration(seconds: 1)`
  /// - a collection or a record of these, such as `<int>[1, 2]`
  ///
  /// A set calls `hashCode` on its elements and a map on its keys, so a
  /// parameter or an object such as `const A()` there can run code. Reading a
  /// variable or a getter can run code too, and the server doesn't tell a
  /// constant from them.
  bool hasNoSideEffect(String path, Range argument) {
    final open = tokenAt(path, argument.start)?.opener;
    final end = offsetOf(path, argument.end);
    return splitAtCommas(open?.inside, areExpressions: true)
            .firstWhereOrNull((entry) => entry.last.end == end)
            ?.let((entry) => _isValue(path, _valueOf(entry))) ??
        false;
  }

  /// Whether creating an object runs the initializer of the field [variable],
  /// and that may have a side effect.
  ///
  /// The initializer of a top-level variable, a static field or a `late` field
  /// runs only when code reads the variable. In an enum or a class with a
  /// `const` constructor, every other initializer is a constant expression.
  bool mayHaveEffectOnCreation(DeclaratorAt variable) {
    final (:path, name: position) = variable;
    final name = tokenAt(path, position);
    if (name == null || name.opener == null || name.next?.lexeme != '=') {
      return false;
    }
    final field = declarationOf(path, name);
    final value = splitAtCommas(
      name.next!.next,
      end: field.range.last,
      areExpressions: true,
    ).first;
    return !field.hasInHeader('late') &&
        !field.hasInHeader('static') &&
        !_hasConstantInitializers(path, name.opener!) &&
        !_isValue(path, value);
  }

  /// Whether the type with the body that starts at [body] is an enum or a class
  /// with a `const` constructor that isn't a `factory`.
  bool _hasConstantInitializers(String path, Token body) {
    final type = declarationOf(path, body);
    return type.hasInHeader('enum') ||
        type.hasInHeader('const') ||
        declarationsIn(path, body).any(
          (member) =>
              member.hasInHeader('const') &&
              !member.hasInHeader('static') &&
              !member.hasInHeader('factory'),
        );
  }

  /// Whether [expression] in [path] is a value or a type that
  /// [hasNoSideEffect] lists. With [isHashed], also whether its `hashCode` runs
  /// no code of the program.
  bool _isValue(String path, TokenRange expression, {bool isHashed = false}) {
    final TokenRange(:first, :last) = expression;
    if (first.lexeme == 'const') {
      return !isHashed && _isConstant(first.next!, last);
    }
    if (expression.tokens.every((token) => token.stringValue != null)) {
      return true;
    }
    // An extension can declare an operator, so only the `-` of a negative
    // number is allowed.
    final number = first.lexeme == '-' ? first.next! : first;
    if (number.kind == .number) {
      return number == last;
    }
    if (first == last && first.isAny(const {'true', 'false', 'null'})) {
      return true;
    }
    if (_isFunctionLiteral(first, last)) {
      return true;
    }
    final open = first.afterTypeArguments!;
    if (open.partner != last) {
      return _namesValue(path, expression, isHashed: isHashed);
    }
    final elements = splitAtCommas(open.inside, areExpressions: true);
    return switch (open.lexeme) {
      // The `hashCode` of a record calls those of its fields.
      '(' => elements.every(
        (field) => _isValue(path, _valueOf(field), isHashed: isHashed),
      ),
      '[' => elements.every((element) => _isValue(path, element)),
      '{' => elements.every((element) => _isElement(path, element)),
      _ => false,
    };
  }

  /// Whether [element] of a set or a map in [path] consists of values, and the
  /// `hashCode` that the collection calls runs no code of the program.
  bool _isElement(String path, TokenRange element) {
    final colon = element.tokens.firstWhereOrNull(
      (token) => token.lexeme == ':',
    );
    if (colon == null) {
      return _isValue(path, element, isHashed: true);
    }
    return colon != element.first &&
        colon != element.last &&
        _isValue(path, .new(element.first, colon.previous!), isHashed: true) &&
        _isValue(path, .new(colon.next!, element.last));
  }

  /// Whether [expression] in [path], such as `p.Status.active`, `C.new` or
  /// `List<int>`, names a parameter, an enum value, a type or a function.
  bool _namesValue(
    String path,
    TokenRange expression, {
    required bool isHashed,
  }) {
    final TokenRange(:first, :last) = expression;
    if (first == last && semanticTokenOf(path, first)?.type == 'parameter') {
      return !isHashed;
    }
    final names = tokens(path).between(first.offset, last.end).toList();
    return names.every((token) => token.isWord || _isInTypeName(token)) &&
        // `p as int` has two names without a `.` between them.
        names.none(
          (token) => token.isWord && token != last && token.next!.isWord,
        ) &&
        names
            .where((token) => token.isWord && token.lexeme != 'new')
            .every(
              (token) => switch (semanticTokenOf(path, token)) {
                SemanticToken(isImportPrefix: true) ||
                SemanticToken(
                  type: 'class' ||
                      'enum' ||
                      'type' ||
                      'typeParameter' ||
                      'enumMember' ||
                      'function',
                ) => true,
                SemanticToken(type: 'method', :final modifiers) =>
                  modifiers.contains('static') ||
                      modifiers.contains('constructor'),
                _ => false,
              },
            );
  }

  static bool _isInTypeName(Token token) =>
      token.isAny(const {'.', ','}) ||
      token.isAny(const {'<', '>'}) && token.partner != null;

  /// Whether the tokens from [first] to [last], which follow a `const`, are a
  /// single object, collection or record, without a member access after it.
  static bool _isConstant(Token first, Token last) {
    var token = first.afterTypeArguments;
    while (token != null && token.isWord) {
      token = token.next?.lexeme == '.'
          ? token.next?.next
          : token.next?.afterTypeArguments;
    }
    if (token?.lexeme == '.') {
      token = token?.next?.next;
    }
    return token != null && token.isOpening && token.partner == last;
  }

  /// Whether the tokens from [first] to [last] are a function literal, such as
  /// `(a) => a` or `<T>(T a) async { … }`.
  static bool _isFunctionLiteral(Token first, Token last) {
    final open = first.afterTypeArguments!;
    if (open.lexeme != '(' || open.partner == last) {
      return false;
    }
    var body = open.partner!.next!;
    while (body.isAny(const {'async', 'sync', '*'})) {
      body = body.next!;
    }
    return body.lexeme == '=>' || body.lexeme == '{' && body.partner == last;
  }

  /// The value of [argument], or of a field of a record, without its name.
  static TokenRange _valueOf(TokenRange argument) =>
      .new(labelOf(argument)?.next?.next ?? argument.first, argument.last);
}
