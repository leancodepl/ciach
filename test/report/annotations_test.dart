/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:ciach/src/report/annotations.dart';
import 'package:test/test.dart';

import '../support/findings.dart';

void main() {
  group('onlyReferencedFromNote', () {
    test('names the only dead referrer without counting others', () {
      expect(
        onlyReferencedFromNote(decl(onlyReferencedFrom: [root])),
        'only referenced from dead _root (lib/a.dart:1)',
      );
    });

    test('names the first dead referrer and counts the others', () {
      expect(
        onlyReferencedFromNote(decl(onlyReferencedFrom: [root, other])),
        'only referenced from dead _root (lib/a.dart:1) and 1 more',
      );
    });

    test('is null for a finding that nothing dead references', () {
      expect(onlyReferencedFromNote(decl()), isNull);
    });
  });
}
