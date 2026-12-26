/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:checks/checks.dart';
import 'package:ciach/src/report/annotations.dart';
import 'package:test/scaffolding.dart';

import '../support/findings.dart';

void main() {
  group('onlyReferencedFromNote', () {
    test('names the only dead referrer without counting others', () {
      check(
        onlyReferencedFromNote(decl(onlyReferencedFrom: [root]), .unused),
      ).equals('only referenced from dead _root (lib/a.dart:1)');
    });

    test('names the first dead referrer and counts the others', () {
      check(
        onlyReferencedFromNote(
          decl(onlyReferencedFrom: [root, other]),
          .unused,
        ),
      ).equals('only referenced from dead _root (lib/a.dart:1) and 1 more');
    });

    test('calls the referrer of a test-only finding test-only', () {
      check(
        onlyReferencedFromNote(decl(onlyReferencedFrom: [root]), .testOnly),
      ).equals('only referenced from test-only _root (lib/a.dart:1)');
    });

    test('is null for a finding that nothing dead references', () {
      check(onlyReferencedFromNote(decl(), .unused)).isNull;
    });
  });
}
