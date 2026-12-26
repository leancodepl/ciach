/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:ciach/src/source/source_index.dart';
import 'package:path/path.dart' as p;
import 'package:pro_lsp/pro_lsp.dart' show Location, Position;

/// A Dart file that is only in memory, for the code that needs no analysis
/// server.
final class ParsedFile {
  ParsedFile(this.source) {
    sources.cacheLines(path, source.split('\n'));
  }

  final String source;
  final sources = SourceIndex();
  final path = p.absolute('parsed.dart');

  /// Returns the position of the first [text] after the first [after].
  Position positionOf(String text, {String after = ''}) =>
      sources.positionOf(path, _offsetOf(text, after));

  /// Returns the range of the first word [name] after the first [after], as a
  /// reference to what it names.
  Location reference(String name, {String after = ''}) {
    final start = _offsetOf(RegExp('\\b$name\\b'), after);
    return .new(
      uri: File(path).uri.toString(),
      range: .new(
        start: sources.positionOf(path, start),
        end: sources.positionOf(path, start + name.length),
      ),
    );
  }

  int _offsetOf(Pattern text, String after) {
    final from = source.indexOf(after);
    final start = from == -1 ? -1 : source.indexOf(text, from + after.length);
    return start == -1
        ? throw ArgumentError('no `$text` after `$after` in `$source`')
        : start;
  }
}
