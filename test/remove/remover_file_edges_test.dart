/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:test/scaffolding.dart';

import '../support/removal.dart';
import '../support/temp_dir.dart';

/// Removing a declaration at the start or the end of a line or of the file.
void main() {
  late Directory tempDir;

  setUp(() => tempDir = createTempDir());

  test('removes a declaration on the first line', () {
    check(
      removeFrom(tempDir, 'void a() {}\nvoid b() {}\n', [
        decl(startLine: 0, startColumn: 0, endLine: 0, endColumn: 11),
      ]),
    ).equals('void b() {}\n');
  });

  test('removes the second declaration on a line', () {
    check(
      removeFrom(tempDir, 'void a() {} void b() {}', [
        decl(startLine: 0, startColumn: 12, endLine: 0, endColumn: 23),
      ]),
    ).equals('void a() {} ');
  });

  test('removes a declaration that ends the file without a line break', () {
    check(
      removeFrom(tempDir, 'void a() {}\nvoid b() {}', [
        decl(startLine: 1, startColumn: 0, endLine: 1, endColumn: 11),
      ]),
    ).equals('void a() {}\n');
  });
}
