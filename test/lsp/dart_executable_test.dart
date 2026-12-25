import 'dart:async';

import 'package:checks/checks.dart';
import 'package:ciach/src/lsp/dart_executable.dart';
import 'package:cli_util/cli_util.dart' show environmentOverridesKey;
import 'package:test/scaffolding.dart';

// The search itself is package:cli_util's; this covers only what ciach adds.
void main() {
  group('findDartExecutable', () {
    test('--dart wins, unchecked', () {
      check(
        findDartExecutable(explicit: '/custom/dart'),
      ).equals('/custom/dart');
    });

    test('nothing found: an error pointing at --dart', () {
      // A compiled binary with no `dart` anywhere on PATH.
      check(
            () => runZoned(
              findDartExecutable,
              zoneValues: {
                environmentOverridesKey: {
                  'PATH': '',
                  '_DART_RESOLVED_EXECUTABLE': '/app/bin/ciach',
                },
              },
            ),
          )
          .throws<DartSdkNotFoundException>()
          .has('message', (e) => e.message)
          .which(
            .it()
              ..contains('--dart')
              ..contains('PATH'),
          );
    });
  });

  test('`executableNeedsShell` is true only for Windows batch scripts', () {
    const expected = {
      r'C:\flutter\bin\dart.bat': true,
      r'C:\x\dart.CMD': true,
      r'C:\dart-sdk\bin\dart.exe': false,
      '/usr/bin/dart': false,
    };

    check({
      for (final path in expected.keys) path: executableNeedsShell(path),
    }).deepEquals(expected);
  });
}
