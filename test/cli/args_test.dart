/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:ciach/src/cli/args.dart';
import 'package:test/test.dart';

void main() {
  group('buildParser', () {
    final parser = buildParser();

    test('declares a negatable flag with its default', () {
      final public = parser.options['public']!;

      expect(
        (
          isFlag: public.isFlag,
          negatable: public.negatable,
          defaultsTo: public.defaultsTo,
        ),
        (isFlag: true, negatable: true, defaultsTo: true),
      );
    });

    test('declares a comma-separated multi-option with its abbreviation', () {
      final kinds = parser.options['kinds']!;

      expect(
        (
          isMultiple: kinds.isMultiple,
          splitCommas: kinds.splitCommas,
          abbr: kinds.abbr,
          valueHelp: kinds.valueHelp,
        ),
        (
          isMultiple: true,
          splitCommas: true,
          abbr: 'k',
          valueHelp: 'kind,kind',
        ),
      );
    });

    test('declares a repeatable option that keeps commas in its values', () {
      expect(parser.options['exclude']!.splitCommas, isFalse);
    });

    test('declares the allowed values of a multi-option with their help', () {
      final also = parser.options['also']!;

      expect(also.allowed, ['overrides', 'tojson', 'union-members']);
      expect(also.allowedHelp?.keys, also.allowed);
    });

    test('declares a single-valued option with its allowed values', () {
      final format = parser.options['format']!;

      expect(
        (isSingle: format.isSingle, abbr: format.abbr),
        (isSingle: true, abbr: 'f'),
      );
      expect(format.allowed, contains('json'));
    });

    test('formats the default of an `int` option as a string', () {
      expect(parser.options['concurrency']!.defaultsTo, '16');
    });

    test('leaves out the options that have no command-line name', () {
      expect(
        parser.options.keys,
        isNot(contains(anyOf('path', 'entry-points'))),
      );
    });

    test('leaves a positional argument in `rest`', () {
      expect(parser.parse(['some/package', '--no-public']).rest, [
        'some/package',
      ]);
    });

    test('heads each group of options with its name, in order', () {
      final headings = [
        'What to report',
        'Which files',
        'Exit code and removal',
        'Output',
        'Analysis server',
      ];

      expect(
        parser.usage.split('\n').where(headings.contains).toList(),
        headings,
      );
    });
  });
}
