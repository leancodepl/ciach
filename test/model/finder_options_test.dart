/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:ciach/ciach.dart';
import 'package:test/test.dart';

void main() {
  final options = FinderOptions(rootPath: '.');

  test('does not report the members of a sealed union by default', () {
    expect(options.unusedUnionMembers, isFalse);
  });

  test('does not report `toJson` methods by default', () {
    expect(options.reportToJson, isFalse);
  });
}
