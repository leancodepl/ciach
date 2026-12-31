/*
 * AI-Provenance:
 *   model: claude-opus-4-8
 *   harness: Claude Code
 *   plugins:
 *     - lean-ai-provenance
 *   skills:
 *     - mark-ai-provenance
 */

import 'dart:io';

import 'package:ciach/src/lsp/exceptions.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/lsp/outline.dart';
import 'package:ciach/src/lsp/problems.dart';
import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/source/dart_tokens.dart';
import 'package:ciach/src/source/declaration_tokens.dart';
import 'package:ciach/src/source/ignore_markers.dart';
import 'package:ciach/src/source/line_starts.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:ciach/src/util/cached_map.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:ciach/src/util/files.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location, Position, Range;

const _noSemanticTokens =
    'Could not read comments and annotations; findings may be missed.';

/// The text of a file, with what is read from it on first use.
final class _SourceFile {
  _SourceFile(this.content);

  final String content;

  late final tokens = DartTokens.of(content);
  late final ignoreMarkers = IgnoreMarkers.parse(content);
  late final lineStarts = lineStartsOf(content);

  /// The declarations with each bracket around them, or those of the file for
  /// `null`.
  late final declarationsIn = CachedMap<Token?, List<DeclarationTokens>>(
    (body) => [
      ...DeclarationTokens.from(switch (body) {
        Token(:final inside) => inside,
        null => tokens.all.firstOrNull,
      }),
    ],
  );
}

/// Per-file view of the source under analysis: its content, line starts and
/// syntax, plus the server's semantic tokens, each cached on first use.
class SourceIndex {
  SourceIndex()
    : _files = CachedMap((path) => .new(readSource(path) ?? '')),
      _semanticTokens = {},
      _pendingSemanticTokens = {},
      _scanned = {},
      _readsMarkers = true;

  /// The same files and tokens as in [other], read as if no file had a
  /// `// ciach:ignore` marker or range.
  SourceIndex.withoutMarkers(SourceIndex other)
    : _files = other._files,
      _semanticTokens = other._semanticTokens,
      _pendingSemanticTokens = other._pendingSemanticTokens,
      _scanned = other._scanned,
      _readsMarkers = false;

  final CachedMap<String, _SourceFile> _files;
  final Map<String, List<SemanticToken>> _semanticTokens;

  /// The requests for semantic tokens that have not answered yet, so that
  /// two callers that need the same file's tokens send one request.
  final Map<String, Future<List<SemanticToken>>> _pendingSemanticTokens;
  final Set<String> _scanned;
  final bool _readsMarkers;

  /// The absolute file path a reference [uri] points at.
  static String pathOf(String uri) => _pathOf[uri];

  /// The path of each URI. The references of one scan name the same few files
  /// many thousands of times.
  static final _pathOf = CachedMap<String, String>(
    (uri) => Uri.parse(uri).toFilePath(),
  );

  /// The absolute file path that [uri] points at, or `null` when [uri] isn't
  /// a `file:` URI, such as `dart:core`.
  static String? filePathOf(String uri) => Uri.parse(
    uri,
  ).let((uri) => uri.isScheme('file') ? uri.toFilePath() : null);

  /// The files opened for this run — every path passed to [cacheContent].
  Iterable<String> get scannedPaths => _scanned;

  void cacheSemanticTokens(String path, List<SemanticToken> tokens) {
    _semanticTokens[path] = tokens;
  }

  List<SemanticToken>? semanticTokens(String path) => _semanticTokens[path];

  /// Returns the semantic tokens of [path], which [client] sends the first
  /// time they are needed, or an empty list if the server has none. A file
  /// without tokens reads as all code, which only keeps declarations.
  Future<List<SemanticToken>> semanticTokensOf(
    LspClient client,
    String path,
  ) async =>
      _semanticTokens[path] ??
      await (_pendingSemanticTokens[path] ??= _requestSemanticTokens(
        client,
        path,
      ));

  /// Requests the semantic tokens of [path] from [client] and caches them.
  Future<List<SemanticToken>> _requestSemanticTokens(
    LspClient client,
    String path,
  ) async {
    var tokens = const <SemanticToken>[];
    try {
      tokens = await client.semanticTokens(
        File(path).uri,
        content(path).split('\n'),
      );
    } on LspRequestException catch (e) {
      recordProblem(_noSemanticTokens, e, path: path);
    }
    cacheSemanticTokens(path, tokens);
    return tokens;
  }

  bool hasSemanticTokens(String path) => _semanticTokens.containsKey(path);

  /// The tokens from the start of [outline]'s code to its name, such as
  /// `abstract` and `class` in `abstract class Api`.
  Iterable<SemanticToken> tokensBeforeName(String path, Outline outline) =>
      outline.element.range?.let(
        (name) =>
            semanticTokens(path)?.between(outline.codeRange.start, name.start),
      ) ??
      const [];

  /// The tokens of [outline]'s doc comment and annotations.
  Iterable<SemanticToken> leadingMetadata(String path, Outline outline) =>
      semanticTokens(
        path,
      )?.between(outline.range.start, outline.codeRange.start) ??
      const [];

  /// Records the [content] of a file already opened in the analysis server, so
  /// that it isn't read from disk again, and marks the file as scanned.
  void cacheContent(String path, String content) {
    _files[path] = .new(content);
    _scanned.add(path);
  }

  /// The full text of [path], read (and cached) on demand.
  String content(String path) => _files[path].content;

  /// The tokens of the file at [path].
  DartTokens tokens(String path) => _files[path].tokens;

  /// Returns the token that starts at [position] in [path].
  ///
  /// Returns `null` for a file in which a bracket, a string or a comment has no
  /// end, because the brackets around the token are then unknown.
  Token? tokenAt(String path, Position position) => tokens(path).isBalanced
      ? offsetOf(path, position)?.let(tokens(path).at)
      : null;

  /// [tokenAt] the start of [ref].
  Token? tokenAtRef(Location ref) => tokenAt(pathOf(ref.uri), ref.range.start);

  /// Whether the syntax of the file with [ref] is unknown, as [tokenAt] says.
  /// When it is known, a reference without a token is in a comment.
  bool hasUnknownSyntax(Location ref) => !tokens(pathOf(ref.uri)).isBalanced;

  /// The declarations in [path] with the bracket [body] around them, or those
  /// of the file when it is `null`.
  List<DeclarationTokens> declarationsIn(String path, Token? body) =>
      _files[path].declarationsIn[body];

  /// The declaration in [path] that has [token] in it but not in a bracket.
  DeclarationTokens declarationOf(String path, Token token) => declarationsIn(
    path,
    token.opener,
  ).lastWhere((declaration) => declaration.range.first.offset <= token.offset);

  /// The range in [path] from the offset [start] to the offset [end].
  Range rangeBetween(String path, int start, int end) =>
      .new(start: positionOf(path, start), end: positionOf(path, end));

  /// The location of [token] in [path].
  Location locationOf(String path, Token token) => .new(
    uri: File(path).uri.toString(),
    range: rangeBetween(path, token.offset, token.end),
  );

  /// The semantic token of [token], an identifier in the file at [path].
  SemanticToken? semanticTokenOf(String path, Token token) =>
      semanticTokens(path)?.startingAt(positionOf(path, token.offset));

  /// The `// ciach:` markers of the file at [path].
  IgnoreMarkers ignoreMarkers(String path) =>
      _readsMarkers ? _files[path].ignoreMarkers : .none;

  List<int> lineStarts(String path) => _files[path].lineStarts;

  /// The LSP position of [offset] in [path]'s content.
  Position positionOf(String path, int offset) =>
      positionIn(lineStarts(path), offset);

  /// Absolute offset of an LSP [position] in [path]'s content, or `null` if out
  /// of range. LSP columns are UTF-16 code units, which is exactly how Dart
  /// indexes a `String`, so the arithmetic needs no conversion.
  int? offsetOf(String path, Position position) {
    final starts = lineStarts(path);
    if (position.line < 0 || position.line >= starts.length) {
      return null;
    }
    final offset = starts[position.line] + position.character;
    if (offset < 0 || offset > content(path).length) {
      return null;
    }
    return offset;
  }

  /// The offsets of [range] in [path]'s content, or `null` if it is out of
  /// range.
  ({int start, int end})? offsetsOf(String path, Range range) =>
      switch ((offsetOf(path, range.start), offsetOf(path, range.end))) {
        (final start?, final end?) => (start: start, end: end),
        _ => null,
      };

  /// Returns the text at [range] in [path]'s content, or `null` if it is out
  /// of range.
  String? textOf(String path, Range range) => switch (offsetsOf(path, range)) {
    (:final start, :final end) => content(path).substring(start, end),
    null => null,
  };

  /// Whether [keyword] is in [range] of [path], or `null` when the tokens of
  /// [path] are unknown.
  bool? hasKeyword(
    String keyword, {
    required String path,
    required Range range,
  }) => semanticTokens(path)
      ?.between(range.start, range.end)
      .any((token) => token.isKeywordNamed(keyword));

  /// Returns [path]'s content with each of [replacements] written over the
  /// text at its offset, so that no position moves.
  String contentWith(
    String path,
    Iterable<({int offset, String text})> replacements,
  ) => replacements.fold(
    content(path),
    (text, replacement) => text.replaceRange(
      replacement.offset,
      replacement.offset + replacement.text.length,
      replacement.text,
    ),
  );
}

extension LocationCovers on Location {
  /// Whether [other] starts in this range, in the same file.
  bool covers(Location other) =>
      SourceIndex.pathOf(uri) == SourceIndex.pathOf(other.uri) &&
      range.contains(other.range.start);
}
