/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:checks/checks.dart';
import 'package:ciach_lints/src/names.dart';
import 'package:test/scaffolding.dart';

void main() {
  group('`withoutLeadingUnderscores`', () {
    test('drops the underscore that starts `_items`', () {
      check(withoutLeadingUnderscores('_items')).equals('items');
    });

    test('drops both underscores that start `__items`', () {
      check(withoutLeadingUnderscores('__items')).equals('items');
    });

    test('keeps `items`, which starts with a letter', () {
      check(withoutLeadingUnderscores('items')).equals('items');
    });

    test('keeps the underscores after the first letter of `_all_items_`', () {
      check(withoutLeadingUnderscores('_all_items_')).equals('all_items_');
    });

    test('returns `null` for `_`', () {
      check(withoutLeadingUnderscores('_')).isNull;
    });

    test('returns `null` for `__`, which has only underscores', () {
      check(withoutLeadingUnderscores('__')).isNull;
    });
  });
}
