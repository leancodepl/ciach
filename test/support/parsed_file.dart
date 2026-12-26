/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:path/path.dart' as p;
import 'package:pro_lsp/pro_lsp.dart' show Location, Position, SymbolKind;

import 'package_removal.dart';

/// A Dart file that is only in memory.
final class ParsedFile {
  ParsedFile(this.source, {String? path})
    : path = path ?? p.absolute('parsed.dart') {
    sources.cacheLines(this.path, source.split('\n'));
  }

  final String source;
  final String path;
  final sources = SourceIndex();

  Uri get uri => File(path).uri;

  /// Returns the position of the first [text] after the first [after].
  Position positionOf(String text, {String after = ''}) =>
      sources.positionOf(path, _offsetOf(text, after));

  /// Returns the range of the first word [name] after the first [after], as a
  /// reference to what it names.
  Location reference(String name, {String after = ''}) {
    final start = _offsetOf(RegExp('\\b$name\\b'), after);
    return .new(
      uri: uri.toString(),
      range: .new(
        start: sources.positionOf(path, start),
        end: sources.positionOf(path, start + name.length),
      ),
    );
  }

  /// Returns a semantic token for the first [text] after the first [after].
  SemanticToken token(
    String text,
    String type, {
    String after = '',
    Set<String> modifiers = const {},
  }) {
    final Position(:line, :character) = positionOf(text, after: after);
    return .new(
      line: line,
      character: character,
      length: text.length,
      type: type,
      modifiers: modifiers,
      text: text,
    );
  }

  /// Returns [source] after `--remove` deletes a finding of [kind] for each
  /// of [cuts], which maps the range of a finding to its `cut`.
  String withoutCuts(
    Map<DeclarationRange, DeclarationRange?> cuts, {
    SymbolKind kind = .function,
  }) => removeFrom(source, [
    for (final MapEntry(key: range, value: cut) in cuts.entries)
      .new(
        name: 'x',
        kind: kind,
        filePath: 'lib.dart',
        line: range.startLine + 1,
        column: range.startColumn + 1,
        isPrivate: false,
        range: range,
        fullRange: range,
        cut: cut,
      ),
  ]);

  int _offsetOf(Pattern text, String after) {
    final from = source.indexOf(after);
    final start = from == -1 ? -1 : source.indexOf(text, from + after.length);
    return start == -1
        ? throw ArgumentError('no `$text` after `$after` in `$source`')
        : start;
  }
}
