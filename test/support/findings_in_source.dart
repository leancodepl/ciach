/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

/// Findings whose code is given as text, for the tests of `--remove`.
library;

import 'package:ciach/ciach.dart';
import 'package:ciach/src/source/line_starts.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:pro_lsp/pro_lsp.dart' show Range;

/// Returns the range of the first [code] in [source].
DeclarationRange rangeOf(String source, String code) =>
    _range(source, _offsetOf(source, code), code.length);

/// Returns a finding for the first [code] in [source]. Its doc comment starts
/// at the last [doc] before [code], and [cut] is the first such text in
/// [source].
UnusedDeclaration findingOf(
  String source,
  String code, {
  String? doc,
  String? cut,
  String filePath = 'lib.dart',
  SymbolKind kind = .function,
  bool isEnumValue = false,
  bool removalBlocked = false,
  List<CoupledRemoval> coupledRemovals = const [],
}) {
  final start = _offsetOf(source, code);
  final range = _range(source, start, code.length);
  final docStart = doc?.let((doc) => source.lastIndexOf(doc, start)) ?? start;
  return .new(
    name: 'x',
    kind: kind,
    filePath: filePath,
    line: range.startLine + 1,
    column: range.startColumn + 1,
    isPrivate: false,
    isEnumValue: isEnumValue,
    removalBlocked: removalBlocked,
    coupledRemovals: coupledRemovals,
    range: range,
    fullRange: _range(source, docStart, start + code.length - docStart),
    cut: cut?.let((cut) => rangeOf(source, cut)),
  );
}

int _offsetOf(String source, String code) => switch (source.indexOf(code)) {
  -1 => throw ArgumentError('no `$code` in `$source`'),
  final offset => offset,
};

DeclarationRange _range(String source, int start, int length) {
  final starts = lineStartsOf(source);
  return Range(
    start: positionIn(starts, start),
    end: positionIn(starts, start + length),
  ).toDeclarationRange;
}
