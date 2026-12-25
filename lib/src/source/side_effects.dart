/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/source/dart_syntax.dart';
import 'package:ciach/src/source/declarator_cuts.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/util/extensions.dart';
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
  bool hasNoSideEffect(String path, Range argument) =>
      nodeAt(path, argument.start)
          ?.thisOrAncestorMatching((node) => node.parent is ArgumentList)
          ?.let((node) => _isValue(path, _valueOf(node))) ??
      false;

  /// Whether creating an object runs the initializer of the field [variable],
  /// and that may have a side effect.
  ///
  /// The initializer of a top-level variable, a static field or a `late` field
  /// runs only when code reads the variable. In an enum or a class with a
  /// `const` constructor, every other initializer is a constant expression.
  bool mayHaveEffectOnCreation(DeclaratorAt variable) => switch (nodeAt(
    variable.path,
    variable.name,
  )) {
    VariableDeclaration(
      :final initializer?,
      isLate: false,
      parent: AstNode(parent: FieldDeclaration(isStatic: false) && final field),
    ) =>
      !_hasConstantInitializers(field) && !_isValue(variable.path, initializer),
    _ => false,
  };

  /// Whether the type that declares [field] is an enum or a class with a
  /// `const` constructor that isn't a `factory`.
  static bool _hasConstantInitializers(FieldDeclaration field) {
    final type = field.thisOrAncestorOfType<CompilationUnitMember>()!;
    return type is EnumDeclaration ||
        [...type.childEntities, ...field.parent!.childEntities].any(
          (child) => switch (child) {
            ConstructorDeclaration(
              :final constKeyword,
              :final factoryKeyword,
            ) =>
              constKeyword != null && factoryKeyword == null,
            PrimaryConstructorDeclaration(:final constKeyword) =>
              constKeyword != null,
            _ => false,
          },
        );
  }

  /// Whether [node] in [path] is a value or a type that [hasNoSideEffect]
  /// lists. With [isHashed], also whether its `hashCode` runs no code of the
  /// program.
  bool _isValue(String path, AstNode node, {bool isHashed = false}) =>
      switch (node) {
        IntegerLiteral() ||
        DoubleLiteral() ||
        BooleanLiteral() ||
        NullLiteral() ||
        SimpleStringLiteral() ||
        FunctionExpression() => true,
        AdjacentStrings(:final strings) => strings.every(
          (string) => _isValue(path, string),
        ),
        // An extension can declare an operator, so only the `-` of a negative
        // number is allowed.
        PrefixExpression(
          operator: Token(type: .MINUS),
          operand: IntegerLiteral() || DoubleLiteral(),
        ) =>
          true,
        InstanceCreationExpression(keyword: Token(keyword: .CONST)) ||
        TypedLiteral(constKeyword: _?) ||
        RecordLiteral(constKeyword: _?) => !isHashed,
        ParenthesizedExpression(:final expression) => _isValue(
          path,
          expression,
          isHashed: isHashed,
        ),
        // The `hashCode` of a record calls those of its fields.
        RecordLiteral(:final fields) => fields.every(
          (field) => _isValue(path, _valueOf(field), isHashed: isHashed),
        ),
        ListLiteral(:final elements) => elements.every(
          (element) => _isValue(path, element),
        ),
        SetOrMapLiteral(:final elements) => elements.every(
          (element) => switch (element) {
            MapLiteralEntry(:final key, :final value) =>
              _isValue(path, key, isHashed: true) && _isValue(path, value),
            _ => _isValue(path, element, isHashed: true),
          },
        ),
        SimpleIdentifier(:final token)
            when semanticTokenOf(path, token)?.type == 'parameter' =>
          !isHashed,
        Identifier() ||
        PropertyAccess() ||
        DotShorthandPropertyAccess() ||
        ConstructorReference() ||
        FunctionReference() ||
        TypeLiteral() => _namesValue(path, node),
        _ => false,
      };

  /// Whether [name] in [path], such as `p.Status.active`, `C.new` or
  /// `List<int>`, names an enum value, a type or a function.
  bool _namesValue(String path, AstNode name) => syntax(path)
      .tokensBetween(name.offset, name.end)
      .every(
        (token) =>
            // The target of a name can be a call, as in `f().call`.
            token.type != .OPEN_PAREN &&
            (!token.isIdentifier ||
                switch (semanticTokenOf(path, token)) {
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
                }),
      );

  /// The value of [argument], or of a field of a record, without its name.
  static AstNode _valueOf(AstNode argument) => labelOf(argument) == null
      ? argument
      : argument.childEntities.whereType<Expression>().last;
}
