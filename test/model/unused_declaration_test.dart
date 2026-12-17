/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:ciach/src/model/unused_declaration.dart';
import 'package:test/test.dart';

import '../support/findings.dart';

void main() {
  group('copyWith', () {
    test('replaces whether removal is blocked, and the hint', () {
      final blocked = decl().copyWith(removalBlocked: true, hint: 'a hint');
      expect((blocked.removalBlocked, blocked.hint), (true, 'a hint'));
    });

    test('keeps whether removal is blocked, and the hint, when not given', () {
      final kept = decl(
        removalBlocked: true,
        hint: 'a hint',
      ).copyWith(coupledRemovals: const []);
      expect((kept.removalBlocked, kept.hint), (true, 'a hint'));
    });

    test('replaces the cut', () {
      const cut = (startLine: 1, startColumn: 2, endLine: 1, endColumn: 9);
      expect(decl().copyWith(cut: cut).cut, cut);
    });
  });

  test('compareByLocation orders by file, then line, then column', () {
    final sorted = [
      decl(name: 'later', filePath: 'lib/b.dart', line: 1),
      decl(name: 'third', line: 9, column: 2),
      decl(name: 'second', line: 4, column: 8),
      decl(name: 'first', line: 4, column: 2),
    ]..sort(compareByLocation);
    expect(sorted.map((d) => d.name), ['first', 'second', 'third', 'later']);
  });
}
