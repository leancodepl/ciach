/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:test/test.dart';

import '../support/removal.dart';

/// Removing a declaration at the start or the end of a line or of the file.
void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = .systemTemp.createTempSync('ciach_remover_file_edges_test_');
  });

  tearDown(() {
    tempDir.deleteSync(recursive: true);
  });

  test('removes a declaration on the first line', () {
    expect(
      removeFrom(tempDir, 'void a() {}\nvoid b() {}\n', [
        decl(startLine: 0, startColumn: 0, endLine: 0, endColumn: 11),
      ]),
      'void b() {}\n',
    );
  });

  test('removes the second declaration on a line', () {
    expect(
      removeFrom(tempDir, 'void a() {} void b() {}', [
        decl(startLine: 0, startColumn: 12, endLine: 0, endColumn: 23),
      ]),
      'void a() {} ',
    );
  });

  test('removes a declaration that ends the file without a line break', () {
    expect(
      removeFrom(tempDir, 'void a() {}\nvoid b() {}', [
        decl(startLine: 1, startColumn: 0, endLine: 1, endColumn: 11),
      ]),
      'void a() {}\n',
    );
  });
}
