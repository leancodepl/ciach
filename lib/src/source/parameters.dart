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

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:ciach/src/lsp/outline.dart';
import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/source/dart_syntax.dart';
import 'package:ciach/src/source/list_entries.dart';
import 'package:ciach/src/source/source_index.dart';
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
    required this.index,
    required this.kind,
    required this.isNamed,
    required this.isOptional,
    required this.startLine,
  });

  /// The token of the name.
  final SemanticToken name;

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
    final list = switch (_functionAt(path, function)) {
      FunctionDeclaration(:final functionExpression) =>
        functionExpression.parameters,
      MethodDeclaration(:final parameters) => parameters,
      ConstructorDeclaration(:final parameters) => parameters,
      PrimaryConstructorDeclaration(:final formalParameters) =>
        formalParameters,
      _ => null,
    };
    if (list == null || semanticTokens(path) == null) {
      return null;
    }
    return (
      list: parameterEntriesOf(path, list),
      parameters: [
        for (final (i, parameter) in list.parameters.indexed)
          if (parameter.name case final name?)
            if (semanticTokenOf(path, name) case final token?)
              .new(
                token,
                index: i,
                kind: _kindOf(parameter, name),
                isNamed: parameter.isNamed,
                isOptional: parameter.isOptional,
                startLine: positionOf(
                  path,
                  offsetWithDocComment(_firstTokenOf(parameter, name)),
                ).line,
              ),
      ],
    );
  }

  /// Whether [function] in [path] runs code that could read its parameters: it
  /// has a body, or it is a constructor, whose initializers can read them. A
  /// redirecting factory and an `external` constructor run none.
  bool canReadParameters(String path, Outline function) => switch (_functionAt(
    path,
    function,
  )) {
    FunctionDeclaration(functionExpression: FunctionExpression(:final body)) ||
    MethodDeclaration(:final body) => body is! EmptyFunctionBody,
    ConstructorDeclaration(
      :final externalKeyword,
      :final redirectedConstructor,
    ) =>
      externalKeyword == null && redirectedConstructor == null,
    PrimaryConstructorDeclaration() => true,
    _ => false,
  };

  /// The declaration of [function] in [path].
  AstNode? _functionAt(String path, Outline function) =>
      nodeAt(
        path,
        // `factory() => …` has no name.
        function.element.range?.start ?? function.codeRange.start,
      )?.thisOrAncestorMatching(
        (node) =>
            node is FunctionDeclaration ||
            node is MethodDeclaration ||
            node is ConstructorDeclaration ||
            node is PrimaryConstructorDeclaration,
      );

  /// The kind of [parameter], which [name] names. The classes for the forms of
  /// a parameter differ between the supported versions of the analyzer, so this
  /// reads the tokens.
  static ParameterKind _kindOf(FormalParameter parameter, Token name) =>
      switch (name.previous) {
        Token(type: .PERIOD, previous: Token(keyword: .SUPER)) =>
          .superParameter,
        Token(type: .PERIOD) => .field,
        _ when _isDeclaring(parameter, name) => .field,
        _ => .plain,
      };

  /// Whether [parameter], which [name] names, declares a field: `var` or
  /// `final` stands before its type in a primary constructor.
  static bool _isDeclaring(FormalParameter parameter, Token name) {
    if (parameter.thisOrAncestorOfType<PrimaryConstructorDeclaration>() ==
        null) {
      return false;
    }
    var token =
        parameter.metadata.endToken?.next ?? _firstTokenOf(parameter, name);
    while (token.keyword == .REQUIRED || token.keyword == .COVARIANT) {
      token = token.next!;
    }
    return token.keyword == .VAR || token.keyword == .FINAL;
  }

  /// The first token of [parameter] after its doc comment. [name] is its name.
  static Token _firstTokenOf(FormalParameter parameter, Token name) {
    var token = name;
    while (token.previous!.offset >= parameter.offset) {
      token = token.previous!;
    }
    return token;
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
    final value = nodeAt(path, read.start);
    final list = switch (value?.parent) {
      final namedArgument? when labelOf(namedArgument) != null =>
        namedArgument.parent,
      final parent => parent,
    };
    return value == null ||
        list is ArgumentList && list.parent is SuperConstructorInvocation;
  }

  /// Whether [loc] is the name of a `super.x` parameter, also when the syntax
  /// of its file is unknown.
  bool isSuperParameter(Location loc) => switch (nodeAtRef(loc)) {
    null || SuperFormalParameter() => true,
    _ => false,
  };
}
