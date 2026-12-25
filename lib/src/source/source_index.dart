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

import 'package:analyzer/dart/ast/ast.dart' show CompilationUnit;
import 'package:ciach/src/lsp/exceptions.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/lsp/outline.dart';
import 'package:ciach/src/lsp/problems.dart';
import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/source/comment_stripping.dart';
import 'package:ciach/src/source/dart_syntax.dart';
import 'package:ciach/src/source/ignore_markers.dart';
import 'package:ciach/src/source/line_starts.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:ciach/src/util/cached_map.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:pro_lsp/pro_lsp.dart'
    show Location, Position, Range, SelectionRange;

const _noSemanticTokens =
    'Could not read comments and annotations; findings may be missed.';

/// Per-file view of the source under analysis: its lines, content, line starts
/// and syntax, plus the server's semantic tokens and selection ranges, each
/// cached on first use.
class SourceIndex {
  final _lines = CachedMap<String, List<String>>(
    (path) => readFile(path)?.split('\n') ?? const [],
  );
  final _semanticTokens = <String, List<SemanticToken>>{};

  /// The requests for semantic tokens that have not answered yet, so that
  /// two callers that need the same file's tokens send one request.
  final _pendingSemanticTokens = <String, Future<List<SemanticToken>>>{};
  final _selectionRanges = <String, Map<(int, int), SelectionRange>>{};
  late final _content = CachedMap<String, String>(
    (path) => lines(path).join('\n'),
  );
  late final _syntax = CachedMap<String, CompilationUnit>(
    (path) => parseDart(content(path)).unit,
  );
  late final _codeWithoutComments = CachedMap<String, String>(
    (path) => stripComments(content(path)),
  );
  late final _ignoreMarkers = CachedMap<String, IgnoreMarkers>(
    (path) => .parse(content(path)),
  );
  late final _lineStarts = CachedMap<String, List<int>>(
    (path) => lineStartsOf(content(path)),
  );
  final _scanned = <String>{};

  /// The absolute file path a reference [uri] points at.
  static String pathOf(String uri) => Uri.parse(uri).toFilePath();

  /// The absolute file path that [uri] points at, or `null` when [uri] isn't
  /// a `file:` URI, such as `dart:core`.
  static String? filePathOf(String uri) => Uri.parse(
    uri,
  ).let((uri) => uri.isScheme('file') ? uri.toFilePath() : null);

  /// The files opened for this run — every path passed to [cacheLines].
  Iterable<String> get scannedPaths => _scanned;

  /// Reads [path] from disk, returning `null` if it can't be read.
  static String? readFile(String path) {
    try {
      return File(path).readAsStringSync();
    } on FileSystemException {
      return null;
    }
  }

  /// The lines of the file at [path], read (and cached) on demand.
  List<String> lines(String path) => _lines[path];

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
      tokens = await client.semanticTokens(File(path).uri, lines(path));
    } on LspRequestException catch (e) {
      recordProblem(_noSemanticTokens, e, path: path);
    }
    cacheSemanticTokens(path, tokens);
    return tokens;
  }

  bool hasSemanticTokens(String path) => _semanticTokens.containsKey(path);

  void cacheSelectionRange(
    String path,
    Position position,
    SelectionRange selectionRange,
  ) {
    _selectionRanges.putIfAbsent(
      path,
      () => {},
    )[(position.line, position.character)] = selectionRange;
  }

  /// The syntax nodes enclosing [position] in [path], innermost first.
  SelectionRange? selectionRangeAt(String path, Position position) =>
      _selectionRanges[path]?[(position.line, position.character)];

  /// Returns the smallest syntax node around the start of [range] in [path]
  /// that goes past the end of [range], such as `f(1)` for the name `f` in it.
  /// Needs the selection range at the start of [range].
  SelectionRange? nodePast(String path, Range range) {
    var node = selectionRangeAt(path, range.start);
    while (node != null && node.range.end.atOrBefore(range.end)) {
      node = node.parent;
    }
    return node;
  }

  /// Returns the children of the syntax node [parent] in [path] that hold
  /// [positions], in the order of [positions], or `null` when the selection range at one
  /// of [positions] isn't cached or doesn't reach [parent].
  List<Range>? childrenAt(
    String path,
    Range parent,
    Iterable<Position> positions,
  ) {
    // Several of [positions] can lie in one child, as the tokens `int` and
    // `a` do in the parameter `int a`.
    final children = <Range>{};
    for (final position in positions) {
      var node = selectionRangeAt(path, position);
      while (node != null && node.parent?.range != parent) {
        node = node.parent;
      }
      if (node == null) {
        return null;
      }
      children.add(node.range);
    }
    return children.toList();
  }

  /// The tokens from the start of [outline]'s code to its name, such as
  /// `abstract` and `class` in `abstract class Api`.
  Iterable<SemanticToken> tokensBeforeName(String path, Outline outline) =>
      outline.element.range?.let(
        (name) =>
            semanticTokens(path)?.between(outline.codeRange.start, name.start),
      ) ??
      const [];

  /// The start of each token in [range] of [path].
  Iterable<({String path, Position position})> tokenStartsIn(
    String path,
    Range range,
  ) => [
    if (semanticTokens(path) case final tokens?)
      for (final token in tokens.between(range.start, range.end))
        (path: path, position: token.start),
  ];

  /// The tokens of [outline]'s doc comment and annotations.
  Iterable<SemanticToken> leadingMetadata(String path, Outline outline) =>
      semanticTokens(
        path,
      )?.between(outline.range.start, outline.codeRange.start) ??
      const [];

  /// Records the [lines] of a file already opened in the analysis server, so
  /// its content isn't re-read from disk, and marks the file as scanned.
  void cacheLines(String path, List<String> lines) {
    _lines[path] = lines;
    _content.invalidate(path);
    _syntax.invalidate(path);
    _codeWithoutComments.invalidate(path);
    _ignoreMarkers.invalidate(path);
    _lineStarts.invalidate(path);
    _scanned.add(path);
  }

  /// The full text of [path], reconstructed from the cached lines so it matches
  /// the document content the analysis server resolved positions against.
  String content(String path) => _content[path];

  /// The parsed content of the file at [path]. Names in it aren't resolved.
  CompilationUnit syntax(String path) => _syntax[path];

  /// The content of the file at [path], with its comments blanked.
  String codeWithoutComments(String path) => _codeWithoutComments[path];

  /// The `// ciach:` markers of the file at [path].
  IgnoreMarkers ignoreMarkers(String path) => _ignoreMarkers[path];

  List<int> lineStarts(String path) => _lineStarts[path];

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

  /// Returns [path]'s content with the comments in [range] blanked, so that no
  /// position moves. The server's tokens tell where they are, because
  /// [codeWithoutComments] can take a part of a string for a comment.
  String contentWithoutCommentsIn(String path, Range range) {
    final tokens =
        semanticTokens(path)?.between(range.start, range.end).toList() ??
        const [];
    return contentWith(path, [
      for (final (i, token) in tokens.indexed)
        if (token.isComment || _isDocLink(tokens, i))
          (offset: offsetOf(path, token.start)!, text: ' ' * token.length),
    ]);
  }

  /// Whether the token at [index] of [tokens] is the name in a link of a doc
  /// comment, such as `Foo` in `[Foo]`.
  static bool _isDocLink(List<SemanticToken> tokens, int index) {
    if (index == 0 || index == tokens.length - 1) {
      return false;
    }
    final (before, link, after) = (
      tokens[index - 1],
      tokens[index],
      tokens[index + 1],
    );
    return before.isDocComment &&
        before.text.endsWith('[') &&
        before.line == link.line &&
        before.end == link.character &&
        after.isDocComment &&
        after.text.startsWith(']') &&
        after.line == link.line &&
        after.character == link.end;
  }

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
