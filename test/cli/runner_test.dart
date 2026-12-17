/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:ciach/src/cli/args.dart';
import 'package:ciach/src/cli/runner.dart';
import 'package:config/config.dart';
import 'package:test/test.dart';

void main() {
  late StringBuffer out;
  late StringBuffer err;
  late List<String> scannedPaths;
  late CiachRunner runner;

  setUp(() {
    out = .new();
    err = .new();
    scannedPaths = [];
    runner = .new(
      scan: (context) {
        scannedPaths.add(context.config.value(CiachOption.path));
        return 1;
      },
      out: out,
      err: err,
    );
  });

  test('`--help` prints the usage and scans nothing', () async {
    final result = await runner.run(['--help'], env: const {});

    expect(result, isNull);
    expect(scannedPaths, isEmpty);
    expect(
      out.toString(),
      allOf(
        startsWith('ciach '),
        contains('Usage: ciach [options] [path]'),
        contains('--[no-]public'),
        contains('Declaration kinds (-k, --kinds):'),
      ),
    );
  });

  test(
    '`--help` lists `--version` without a negation, and no option for `entry-points`',
    () async {
      await runner.run(['--help'], env: const {});

      expect(
        out.toString(),
        allOf(
          contains('\n--version '),
          isNot(contains('no-]version')),
          isNot(contains('{/entry-points}')),
        ),
      );
    },
  );

  test(
    'a valid command line runs the scan and returns its exit code',
    () async {
      final result = await runner.run(['lib', '--no-public'], env: const {});

      expect(result, 1);
      expect(scannedPaths, ['lib']);
    },
  );

  test('`--config` with `--no-config` is a usage error', () async {
    await expectLater(
      runner.run(['--config', 'c.yaml', '--no-config'], env: const {}),
      throwsA(
        isA<UsageException>().having(
          (e) => e.message,
          'message',
          contains('mutually exclusive: --config, --no-config'),
        ),
      ),
    );
    expect(scannedPaths, isEmpty);
    expect(err.toString(), contains('Usage: ciach [options] [path]'));
  });
}
