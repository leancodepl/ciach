/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

@TestOn('!windows')
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:ciach/src/conventions/gen_l10n.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/dart_executable.dart';
import '../support/finder_log.dart';
import '../support/server_messages.dart';
import '../support/temp_package.dart';

/// A request about a position, with the text of the line from there.
typedef _Request = ({String method, String file, String text});

/// Runs the finder, and checks what it asks the server.
void main() {
  /// Scans a package with [files], and returns its findings, the requests that
  /// the scan sent about a position in one of the files, and the files that it
  /// opened, in order.
  Future<({FinderResult result, List<_Request> requests, List<String> opened})>
  scan(
    Map<String, String> files, {
    List<String> exportedPackages = const [],
    List<Translations> translations = const [],
  }) async {
    final root = writeTempPackage('requests', files).path;
    final log = File(p.join(root, 'requests.log'));
    final dart = writeDartExecutable(
      .new(root),
      'tee "${log.path}" | "${Platform.resolvedExecutable}" "\$@"',
    );
    final result = await Ciach(
      .new(
        rootPath: root,
        dartExecutable: dart,
        exportedPackages: exportedPackages,
        translations: translations,
      ),
    ).run();
    final messages = await messagesIn(log.openRead()).toList();
    return (
      result: result,
      opened: [
        for (final message in messages)
          if (message case {
            'method': 'textDocument/didOpen',
            'params': {'textDocument': {'uri': final String uri}},
          })
            p.relative(p.fromUri(uri), from: root),
      ],
      requests: [
        for (final message in messages)
          if (message case {
            'method': final String method,
            'params': {
              'textDocument': {'uri': final String uri},
              'position': {
                'line': final int line,
                'character': final int character,
              },
            },
          })
            if (p.relative(p.fromUri(uri), from: root) case final file
                when files.containsKey(file))
              (
                method: method,
                file: file,
                text: files[file]!.split('\n')[line].substring(character),
              ),
      ],
    );
  }

  const references = 'textDocument/references';

  test('requests the references of each function once', () async {
    // The functions have an optional parameter that no call passes.
    final (:result, :requests, opened: _) = await scan({
      'lib/a.dart': '''
void f0({int x = 1}) => print(x);
void f1({int x = 1}) => print(x);
void f2({int x = 1}) => print(x);
''',
      'bin/main.dart': '''
import 'package:requests/a.dart';

void main() {
  f0();
  f1();
  f2();
}
''',
    });

    check(
      result.unused,
    ).qualifiedNames.unorderedEquals(['f0.x', 'f1.x', 'f2.x']);
    final ofReferences = requests.where((r) => r.method == references).toList();
    check(ofReferences)
      ..isNotEmpty
      ..deepEquals(ofReferences.toSet().toList());
  });

  test(
    'requests the references of a constructor parameter that no call passes only when a subclass, `super(…)` or `this(…)` may pass it',
    () async {
      final (:result, :requests, opened: _) = await scan({
        'bin/main.dart': '''
class Alone {
  Alone({int alone = 1}) {
    print(alone);
  }
}

class Target {
  Target({int target = 1}) {
    print(target);
  }
}

class Extended {
  Extended({int extended = 1}) {
    print(extended);
  }
}

class Extending extends Extended {
  Extending({super.extended});
}

class Forwarding extends Target {
  Forwarding({int forwarded = 1}) : super(target: forwarded);
}

class Redirecting extends Target {
  Redirecting({super.target});
  Redirecting.named({int redirected = 1}) : this(target: redirected);
}

void main() {
  Alone();
  Extended();
  Extending();
  Forwarding();
  Redirecting.named();
}
''',
      });

      check(result.unused).qualifiedNames.deepEquals(['Alone.new.alone']);
      check({
        for (final parameter in [
          'alone',
          'extended',
          'forwarded',
          'redirected',
        ])
          parameter: requests.any(
            (r) =>
                r.method == references && r.text.startsWith('$parameter = 1'),
          ),
      }).deepEquals({
        'alone': false,
        'extended': true,
        'forwarded': true,
        'redirected': true,
      });
    },
  );

  test(
    'does not request the references of a member that tests and other code use',
    () async {
      final (:result, :requests, opened: _) = await scan(
        {
          'lib/src/helper.dart': '''
class Helper {
  void help() {}
  void onlyTestsCall() {}
}
''',
          'lib/src/z_user.dart': '''
import 'package:requests/src/helper.dart';

void use(Helper helper) => helper.help();
''',
          'bin/main.dart': '''
import 'package:requests/src/helper.dart';
import 'package:requests/src/z_user.dart';

void main() => use(Helper());
''',
          'test/a_test.dart': '''
import 'package:requests/src/helper.dart';

void main() => Helper()
  ..help()
  ..onlyTestsCall();
''',
        },
        exportedPackages: const ['**'],
      );

      check(
        result.testOnly,
      ).qualifiedNames.deepEquals(['Helper.onlyTestsCall']);
      check({
        for (final member in ['help', 'onlyTestsCall'])
          member: requests.any(
            (r) =>
                r.method == references &&
                r.file == 'lib/src/helper.dart' &&
                r.text.startsWith('$member()'),
          ),
      }).deepEquals({'help': false, 'onlyTestsCall': true});
    },
  );

  test(
    'does not look for a use of a member in the names of other declarations',
    () async {
      final (:result, :requests, opened: _) = await scan({
        'bin/main.dart': '''
class _Small {
  static const icon = 1;
}

class _Large {
  static const icon = 2;
}

void main() => print([_Small.icon, _Large.icon]);
''',
      });

      check(result.unused).isEmpty;
      check([
        for (final (:method, file: _, :text) in requests)
          if (method == 'textDocument/definition' && text.startsWith('icon'))
            text,
      ]).unorderedEquals(['icon, _Large.icon]);', 'icon]);']);
    },
  );

  test(
    'requests the references of a translation only when just dead code uses it',
    () async {
      const messages = [
        'used',
        'unused',
        'namesake',
        'namesakeInPattern',
        'documented',
        'usedInDeadCode',
        'usedInTest',
      ];
      final (:result, :requests, opened: _) = await scan(
        {
          'lib/l10n/strings.dart':
              '''
import 'strings_en.dart';

abstract class Strings {
  static Strings of(Object context) => StringsEn();

${messages.map((name) => '  String get $name;').join('\n')}
}
''',
          'lib/l10n/strings_en.dart':
              '''
import 'package:requests/l10n/strings.dart';

class StringsEn extends Strings {
${messages.map((name) => "  @override\n  String get $name => '';").join('\n')}
}
''',
          'bin/main.dart': '''
import 'package:requests/l10n/strings.dart';

extension on Object {
  Strings get l10n => Strings.of(this);
}

/// Prints no [Strings.documented].
void main() {
  const namesake = 1;
  final (:namesakeInPattern) = (namesakeInPattern: 1);
  print([1.l10n.used, namesake, namesakeInPattern]);
  if (Box(2) case Box<int>(:final namesakeInPattern)) {
    print(namesakeInPattern);
  }
}

class Box<T> {
  Box(this.namesakeInPattern);

  final T namesakeInPattern;
}

void dead() => print(1.l10n.usedInDeadCode);
''',
          'test/a_test.dart': '''
import 'package:requests/l10n/strings.dart';

void main() => print(Strings.of(1).usedInTest);
''',
        },
        translations: [
          (dartFile: 'lib/l10n/strings.dart', arbFile: 'lib/l10n/en.arb'),
        ],
      );

      check(result)
        ..unused.qualifiedNames.unorderedEquals([
          'dead',
          for (final name in [
            'unused',
            'namesake',
            'namesakeInPattern',
            'usedInDeadCode',
          ])
            'Strings.$name',
        ])
        ..docOnly.qualifiedNames.deepEquals(['Strings.documented'])
        ..testOnly.qualifiedNames.deepEquals(['Strings.usedInTest']);
      check({
        for (final name in messages)
          name: requests.any(
            (r) =>
                r.method == references &&
                r.file == 'lib/l10n/strings.dart' &&
                r.text.startsWith('$name;'),
          ),
      }).deepEquals({
        'used': false,
        'unused': false,
        'namesake': false,
        'namesakeInPattern': false,
        'documented': false,
        'usedInDeadCode': true,
        'usedInTest': false,
      });
    },
  );

  test(
    'asks only once what a name refers to when an unneeded marker makes ciach scan again',
    () async {
      final warnings = finderLog(.WARNING);
      final (:result, :requests, opened: _) = await scan(
        {
          'lib/l10n/strings.dart': '''
import 'strings_en.dart';

abstract class Strings {
  static Strings of(Object context) => StringsEn();

  String get hello;
}
''',
          'lib/l10n/strings_en.dart': '''
import 'package:requests/l10n/strings.dart';

class StringsEn extends Strings {
  @override
  String get hello => '';
}
''',
          'bin/main.dart': '''
import 'package:requests/l10n/strings.dart';

class _Greeter {
  void greet() {}

  // To find the uses of an operator, ciach changes the files that the server
  // sees.
  _Greeter operator +(int times) => this;
}

void main() => start();

// ciach:ignore
void start() {
  print(Strings.of(1).hello);
  (_Greeter() + 1).greet();
}
''',
        },
        translations: [
          (dartFile: 'lib/l10n/strings.dart', arbFile: 'lib/l10n/en.arb'),
        ],
      );

      check(result.unused).isEmpty;
      check(warnings).length.equals(1);
      check({
        for (final use in ['hello);', 'greet();'])
          use: requests
              .where(
                (r) =>
                    r.method == 'textDocument/definition' &&
                    r.file == 'bin/main.dart' &&
                    r.text.startsWith(use),
              )
              .length,
      }).deepEquals({'hello);': 1, 'greet();': 1});
    },
  );

  test(
    'opens a file again only once after looking up `call` methods and operators',
    () async {
      final (:result, requests: _, :opened) = await scan({
        'lib/a.dart': '''
class Adder {
  int call(int x) => x + 1;
  int operator +(int x) => x;
  int operator -(int x) => x;
}
''',
        'lib/untouched.dart': 'void f() {}',
        'bin/main.dart': '''
import 'package:requests/a.dart';
import 'package:requests/untouched.dart';

void main() {
  print(Adder()(1));
  print(Adder() + 1);
  f();
}
''',
      });

      check(result.unused).qualifiedNames.deepEquals(['Adder.-']);
      // The lookups change the other files, and open them for that.
      check(
        opened.where((file) => file == 'lib/untouched.dart').length,
      ).isLessOrEqual(2);
    },
  );
}
