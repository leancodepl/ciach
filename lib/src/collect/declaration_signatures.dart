/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:ciach/src/lsp/exceptions.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/lsp/outline.dart';
import 'package:ciach/src/util/cached_map.dart';
import 'package:ciach/src/util/extensions.dart';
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

  /// Whether a caller of [node], declared in [owner] when it is a member, may
  /// receive a value of any type: its [signature] is unknown or names
  /// `dynamic` or a bare `Function`, [node] or [owner] has type parameters,
  /// or the signature that the server resolves for a function does, such as
  /// `void f(dynamic cb)` for `void f(cb)`.
  Future<bool> letsCallerReceiveAnyType(
    String path,
    Outline node,
    Outline? owner,
    String? signature,
  ) async {
    final element = node.element;
    if (signature == null ||
        _anyType.hasMatch(signature) ||
        (element.typeParameters ?? '').isNotEmpty ||
        (owner?.element.typeParameters ?? '').isNotEmpty) {
      return true;
    }
    if (element.kind case .field || .topLevelVariable || .enumConstant) {
      return false;
    }
    final resolved =
        await _resolved[(path, element.range?.start ?? node.codeRange.start)];
    return resolved == null || _anyType.hasMatch(resolved);
  }

  /// Returns the signature that the hover at [at] in [path] shows, such as
  /// `void f(dynamic cb)`; `null` when the server shows none.
  Future<String?> _hoverSignature(String path, Position at) async {
    try {
      final hover = await _client.hover(File(path).uri, at);
      return hover?.let(_fencedCode.firstMatch)?.namedGroup('signature');
    } on LspRequestException {
      return null;
    }
  }
}

/// Types that let a caller receive a value of any type: `dynamic`, and a bare
/// `Function`, whose call returns `dynamic`.
final _anyType = RegExp(r'\bdynamic\b|\bFunction\b(?!\s*[(<])');

/// The first fenced code block of a hover: the signature.
final _fencedCode = RegExp(r'```dart\n(?<signature>[^`]*?)\n```');
