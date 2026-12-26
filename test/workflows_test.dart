/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:test/scaffolding.dart';

/// A `uses:` line whose ref is a major or minor version only, such as
/// `actions/checkout@v7` or `@v7.0`, rather than a full release tag.
final _shortTag = RegExp(r'uses:\s*\S+@v\d+(\.\d+)?\s*$');

void main() {
  test('workflows reference each action by a full release tag', () {
    final short = [
      for (final file in Directory('.github/workflows').listSync())
        if (file is File && file.path.endsWith('.yml'))
          for (final (i, line) in file.readAsLinesSync().indexed)
            if (_shortTag.hasMatch(line)) '${file.path}:${i + 1}: $line',
    ];

    check(short).isEmpty;
  });
}
