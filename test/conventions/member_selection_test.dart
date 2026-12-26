/*
 * AI-Provenance:
 *   harness: Claude Code
 */

import 'package:checks/checks.dart';
import 'package:ciach/src/conventions/entry_points.dart';
import 'package:ciach/src/conventions/resolved_declaration.dart';
import 'package:test/scaffolding.dart';

import '../support/declarations.dart';

void main() {
  Iterable<String> selected(
    MemberSelection selection,
    List<ResolvedDeclaration> members,
  ) => members.where(selection.includes).map((member) => member.symbol.name);

  test('`publicMembers` takes every public member but constructors', () {
    check(
      selected(.publicMembers, [
        member('value', .field),
        member('increment', .method),
        member('_hidden', .method),
        member('Counter', .constructor),
      ]),
    ).deepEquals(['value', 'increment']);
  });

  test(
    '`structFields` takes the `external` fields, getters and setters, private ones too',
    () {
      const external = ['external'];
      check(
        selected(.structFields, [
          member('width', .field, keywords: external),
          member('_padding', .field, keywords: external),
          member('count', .field, keywords: const ['static']),
          member('area', .property),
          member('height', .property, keywords: external),
          member('_depth', .property, keywords: external),
          member('reset', .method),
        ]),
      ).deepEquals(['width', '_padding', 'height', '_depth']);
    },
  );

  test('`reflectiveTestMethods` takes the methods that run as tests', () {
    check(
      selected(.reflectiveTestMethods, [
        member('test_parses', .method),
        member('setUp', .method),
        member('helper', .method),
        member('test_field', .field),
      ]),
    ).deepEquals(['test_parses', 'setUp']);
  });
}
