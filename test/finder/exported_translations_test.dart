/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:test/scaffolding.dart';

import '../support/proxy_dart.dart';
import '../support/temp_dir.dart';
import '../support/temp_package.dart';

const _strings = 'lib/src/l10n/strings.dart';

const _returnsLocaleClass = '''
import 'src/l10n/strings_en.dart';

StringsEn english() => StringsEn();
''';

const _callsLookup = '''
import 'src/l10n/strings.dart';

final strings = lookupStrings();
''';

/// Checks which messages of `gen-l10n` ciach reports in a package in
/// `exported-packages`.
void main() {
  /// Returns the messages reported in a package with the libraries [api].
  /// The scan leaves out the files that [excludeGlobs] match.
  Future<List<String>> unusedMessages(
    Map<String, String> api, {
    List<String> excludeGlobs = const [],
    String? dartExecutable,
  }) async {
    final root = writeTempPackage('translations', {
      _strings: '''
import 'strings_en.dart';

abstract class Strings {
  static Strings of(Object context) => lookupStrings();

  String get used;
  String get unused;
}

Strings lookupStrings() => StringsEn();
''',
      'lib/src/l10n/strings_en.dart': '''
import 'strings.dart';

class StringsEn extends Strings {
  @override
  String get used => '';
  @override
  String get unused => '';
}
''',
      'lib/page.dart': '''
import 'src/l10n/strings.dart';

void showPage() => print(Strings.of(1).used);
''',
      ...api,
    });
    final result = await Ciach(
      .new(
        rootPath: root.path,
        exportedPackages: const ['**'],
        excludeGlobs: excludeGlobs,
        dartExecutable: dartExecutable,
        additionalGeneratedGlobs: const ['lib/src/l10n/strings_*.dart'],
        translations: [(dartFile: _strings, arbFile: 'lib/l10n/en.arb')],
      ),
    ).run();
    return [
      for (final finding in result.unused)
        if (finding.filePath == _strings) finding.name,
    ];
  }

  test('reports a message that other packages cannot reach', () async {
    check(await unusedMessages(const {})).deepEquals(['unused']);
  });

  for (final MapEntry(key: name, value: api) in const {
    'an exported localizations class': "export 'src/l10n/strings.dart';",
    'an exported class of a locale': "export 'src/l10n/strings_en.dart';",
    'an exported function that returns the localizations class':
        "export 'src/l10n/strings.dart' show lookupStrings;",
    'an extension that returns the localizations class': '''
import 'src/l10n/strings.dart';

extension StringsOf on Object {
  Strings get strings => Strings.of(this);
}
''',
    'a function that returns the class of a locale': _returnsLocaleClass,
    'a subclass': '''
import 'src/l10n/strings_en.dart';

class Custom extends StringsEn {}
''',
    'a `dynamic` getter': '''
import 'src/l10n/strings.dart';

dynamic get strings => Strings.of(1);
''',
  }.entries) {
    test('keeps a message that other packages reach through $name', () async {
      check(await unusedMessages({'lib/api.dart': api})).isEmpty;
    });
  }

  for (final MapEntry(key: name, value: api) in const {
    'the class of a locale': _returnsLocaleClass,
    'a function that returns the localizations class': _callsLookup,
  }.entries) {
    test(
      'keeps a message that a generated file exposes through $name',
      () async {
        check(await unusedMessages({'lib/api.g.dart': api})).isEmpty;
      },
    );
  }

  test(
    'keeps a message that a generated file exposes through a class that a marker keeps',
    () async {
      check(
        await unusedMessages(const {
          'lib/src/wrapper.dart': '''
import 'l10n/strings.dart';

// ciach:ignore
class Wrapper {
  Strings get strings => lookupStrings();
}
''',
          'lib/api.g.dart': '''
import 'src/wrapper.dart';

Wrapper wrapper() => Wrapper();
''',
        }),
      ).isEmpty;
    },
  );

  test('keeps a message that an excluded file exposes', () async {
    check(
      await unusedMessages(
        const {'lib/api.dart': _callsLookup},
        excludeGlobs: const ['lib/api.dart'],
      ),
    ).isEmpty;
  });

  test(
    'keeps a message when the server cannot give the semantic tokens of a file that exposes it',
    () async {
      check(
        await unusedMessages(
          const {
            'lib/api.dart': '''
import 'src/l10n/strings_en.dart';

class Custom extends StringsEn {}
''',
          },
          dartExecutable: proxyDart(
            createTempDir(),
            method: 'textDocument/semanticTokens/full',
            failingFile: 'lib/api.dart',
          ),
        ),
      ).isEmpty;
    },
    testOn: '!windows',
  );
}
