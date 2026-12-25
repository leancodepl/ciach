/*
 * AI-Provenance:
 *   harness: Claude Code
 */

import 'package:ciach/src/conventions/entry_points.dart';
import 'package:test/test.dart';

import '../support/declarations.dart';

void main() {
  test('`publicMembers` takes every public member but constructors', () {
    expect(
      [
        member('value', .field),
        member('increment', .method),
        member('_hidden', .method),
        member('Counter', .constructor),
      ].where(MemberSelection.publicMembers.includes).map((m) => m.symbol.name),
      ['value', 'increment'],
    );
  });

  test(
    '`structFields` takes the `external` fields, getters and setters, private ones too',
    () {
      expect(
        [
              member('width', .field, keywords: const ['external']),
              member('_padding', .field, keywords: const ['external']),
              member('count', .field, keywords: const ['static']),
              member('area', .property),
              member('height', .property, keywords: const ['external']),
              member('_depth', .property, keywords: const ['external']),
              member('reset', .method),
            ]
            .where(MemberSelection.structFields.includes)
            .map((m) => m.symbol.name),
        ['width', '_padding', 'height', '_depth'],
      );
    },
  );

  test('`reflectiveTestMethods` takes the methods that run as tests', () {
    expect(
      [
            member('test_parses', .method),
            member('setUp', .method),
            member('helper', .method),
            member('test_field', .field),
          ]
          .where(MemberSelection.reflectiveTestMethods.includes)
          .map((m) => m.symbol.name),
      ['test_parses', 'setUp'],
    );
  });
}
