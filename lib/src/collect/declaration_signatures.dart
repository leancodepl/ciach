/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:ciach/src/lsp/exceptions.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/lsp/outline.dart';
import 'package:ciach/src/source/dart_tokens.dart';
import 'package:ciach/src/util/cached_map.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:petitparser/petitparser.dart' hide Token;
import 'package:pro_lsp/pro_lsp.dart' show Position;

/// The signatures of declarations, as the outline gives them or the server
/// resolves them, and whether a signature lets a caller receive a value of
/// any type.
final class DeclarationSignatures {
  DeclarationSignatures(this._client);

  final LspClient _client;

  late final _resolved = CachedMap<(String, Position), Future<String?>>(
    (at) => _hoverSignature(at.$1, at.$2),
  );

  /// Returns the signature of [element] in [path]: its type parameters,
  /// parameters and declared type, or the type that the server infers for a
  /// variable without one; `null` when the server gives no type for it.
  Future<String?> of(String path, OutlineElement element) async =>
      switch (element) {
        OutlineElement(kind: .field || .topLevelVariable, returnType: '') =>
          await _resolved[(path, element.range!.start)],
        OutlineElement(
          :final typeParameters,
          :final parameters,
          :final returnType,
        ) =>
          [?typeParameters, ?parameters, ?returnType].join(' '),
      };

  /// Whether [variable] in [path] can hold `null`, by the type that the server
  /// resolves for it, which spells out a type alias. `false` when the server
  /// gives no type.
  Future<bool> isNullable(String path, OutlineElement variable) async {
    final signature = await _resolved[(path, variable.range!.start)];
    return switch (signature?.let(DartTokens.of).all.lastOrNull) {
      // The type is before the name: `int? x` or `dynamic x`.
      Token(isWord: true, :final previous?) => previous.isAny(const {
        ...{'?', 'dynamic', 'void', 'Null'},
      }),
      _ => false,
    };
  }

  /// Whether a caller of [node], a member of [owner] or a top-level
  /// declaration, may receive a value of any type. That holds when
  /// [signature] is unknown or names `dynamic` or a bare `Function`, when
  /// [node] or [owner] has type parameters, and for an untyped parameter,
  /// such as `cb` in `void f(cb)`.
  Future<bool> letsCallerReceiveAnyType(
    String path,
    Outline node,
    Outline? owner,
    String? signature,
  ) async {
    final element = node.element;
    if (signature == null ||
        _namesAnyType(signature) ||
        (element.typeParameters?.isNotEmpty ?? false) ||
        (owner?.element.typeParameters?.isNotEmpty ?? false)) {
      return true;
    }
    if (element.kind case .field || .topLevelVariable || .enumConstant) {
      return false;
    }
    final resolved =
        await _resolved[(path, element.range?.start ?? node.codeRange.start)];
    return resolved == null || _namesAnyType(resolved);
  }

  /// Returns the signature that the hover at [at] in [path] shows, such as
  /// `void f(dynamic cb)`; `null` when the server shows none.
  Future<String?> _hoverSignature(String path, Position at) async {
    try {
      final hover = await _client.hover(File(path).uri, at);
      return hover?.let(_fencedCode.allMatches).firstOrNull;
    } on LspRequestException {
      return null;
    }
  }
}

/// Whether [signature] names a type that lets a caller receive a value of any
/// type: `dynamic`, or a bare `Function`, whose call returns `dynamic`.
bool _namesAnyType(String signature) => DartTokens.of(signature).all.any(
  (token) =>
      token.lexeme == 'dynamic' ||
      token.lexeme == 'Function' &&
          !(token.next?.isAny(const {'(', '<'}) ?? false),
);

/// A fenced code block of a hover, of which the first one is the signature.
final _fencedCode = pattern('^`')
    .starLazy(string('\n```'))
    .flatten()
    .skip(before: string('```dart\n'), after: string('\n```'));
