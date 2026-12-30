/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:ciach/src/settle/verdict.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/dart_analyze.dart';
import '../support/temp_dir.dart';
import '../support/temp_package.dart';

const _strings = 'lib/l10n/strings.dart';

/// Checks which messages of `gen-l10n` ciach reports.
void main() {
  Future<List<UnusedDeclaration>> unusedIn(Directory root) async =>
      (await Ciach(
        .new(
          rootPath: root.path,
          translations: [(dartFile: _strings, arbFile: 'lib/l10n/en.arb')],
        ),
      ).run()).unused;

  test(
    'keeps a message that only a file in a skipped directory or behind a link uses',
    () async {
      final root = writeTempPackage('translations', {
        _strings: '''
abstract class Strings {
  String get inBuild;
  String get behindLink;
  String get unused;
}
''',
        'lib/build/page.dart': '''
import 'package:translations/l10n/strings.dart';

void build(Strings strings) => print(strings.inBuild);
''',
      });
      final outside = createTempDir()
        ..write('linked.dart', '''
import 'package:translations/l10n/strings.dart';

void linked(Strings strings) => print(strings.behindLink);
''');
      Link(
        p.join(root.path, 'lib', 'linked.dart'),
      ).createSync(p.join(outside.path, 'linked.dart'));

      check([
        for (final finding in await unusedIn(root))
          if (finding.filePath == _strings) finding.name,
      ]).deepEquals(['unused']);
    },
    testOn: '!windows',
  );

  test(
    'looks for messages in handwritten files next to the generated ones',
    () async {
      final root = writeTempPackage('translations', {
        _strings: '''
import 'header.dart';
import 'strings_en.dart';

abstract class Strings {
  static Strings of(Object context) => StringsEn();

  String get inHeader;
  String get inUtils;
  String get unused;
}
''',
        'lib/l10n/strings_en.dart': '''
import 'strings.dart';

class StringsEn extends Strings {
  @override
  String get inHeader => '';
  @override
  String get inUtils => '';
  @override
  String get unused => '';
}
''',
        'lib/l10n/header.dart': '''
import 'strings.dart';

void header(Strings strings) => print(strings.inHeader);
''',
        'lib/l10n/strings_utils.dart': '''
import 'strings.dart';

void utils(Strings strings) => print(strings.inUtils);
''',
        'bin/main.dart': '''
import 'package:translations/l10n/header.dart';
import 'package:translations/l10n/strings.dart';
import 'package:translations/l10n/strings_utils.dart';

void main() {
  header(Strings.of(1));
  utils(Strings.of(1));
}
''',
      });

      check([
        for (final finding in await unusedIn(root))
          if (finding.filePath == _strings) finding.name,
      ]).deepEquals(['unused']);
    },
  );

  test(r'finds the uses of messages with a `$` in their names', () async {
    final root = writeTempPackage('translations', {
      _strings: r'''
abstract class Strings {
  String get after$dot;
  String get inString$;
  String get $inPattern;
  String get price;
  String get price$;
  String get $unused;
}
''',
      'bin/main.dart': r'''
import 'package:translations/l10n/strings.dart';

void main(List<Object> args) {
  final strings = args.first as Strings;
  final Strings(:$inPattern) = strings;
  print(strings.after$dot + $inPattern + '${strings.inString$}$price$');
}

const price = 1;
const price$ = 2;
const $unused = '$price${price$}';
''',
    });

    check([
      for (final finding in await unusedIn(root))
        if (finding.filePath == _strings) finding.name,
    ]).deepEquals(['price', r'price$', r'$unused']);
  });

  group('finds the use of a message whose name other code has too', () {
    final cases = {
      'in an extension': r'''
extension on Strings {
  String get twice => '$save$save';
}

void use(Strings strings) => print(strings.twice);
''',
      'in a pattern': '''
void use(Strings strings) {
  final Strings(save: text) = strings;
  print(text);
}
''',
      'through the class of a locale': '''
void use(Strings strings) => print((strings as StringsEn).save);
''',
      'in an override of a subclass from another file': '''
void use(Object? strings) => print((strings! as Subclass).save);
''',
      'in a pattern of an alias from another file': '''
void use(Object? strings) {
  final Alias(:save) = strings! as Alias;
  print(save);
}
''',
      'in a pattern of a type alias with a type parameter': '''
void use(Object? strings) {
  if (strings case AliasOf<int>(:final save)) print(save);
}
''',
      'in a pattern that assigns to a variable': '''
void use(Strings strings) {
  String save;
  Strings(:save) = strings;
  print(save);
}
''',
      'in a pattern of a mixin application class': '''
mixin M {}

class Applied = StringsEn with M;

void use(Object? strings) {
  if (strings case Applied(:final save)) print(save);
}
''',
      'in a pattern of an extension type': '''
extension type Wrapped(Strings strings) implements Strings {}

void use(Strings strings) {
  final Wrapped(:save) = Wrapped(strings);
  print(save);
}
''',
      'in an override of a class that implements an alias': '''
class Fake implements Alias {
  @override
  String get save => '';
  @override
  String get size => '';
}

void use(Object? strings) => print((strings! as Fake).save);
''',
      'in a cascade after a null check': '''
void use(Strings? strings) => print(strings?..save);
''',
      'in an extension on a subclass from another file': r'''
extension on Subclass {
  String get twice => '$save$save';
}

void use(Object? strings) => print((strings! as Subclass).twice);
''',
      r'in an extension on a subclass with a `$` in its name': r'''
extension on $Subclass {
  String get twice => '$save$save';
}

void use(Object? strings) => print((strings! as $Subclass).twice);
''',
    };
    for (final MapEntry(key: name, value: code) in cases.entries) {
      test(name, () async {
        final root = writeTempPackage('translations', {
          _strings: '''
import 'strings_en.dart';

abstract class Strings {
  static Strings of(Object context) => StringsEn();

  String get save;
  String get size;
}
''',
          'lib/l10n/strings_en.dart': '''
import 'strings.dart';

class StringsEn extends Strings {
  @override
  String get save => '';
  @override
  String get size => '';
}
''',
          'lib/names.dart': switch (code) {
            _ when code.contains('Alias') =>
              '''
import 'package:translations/l10n/strings.dart';

typedef Alias = Strings;
typedef AliasOf<T> = Strings;
''',
            _ when code.contains(r'$Subclass') =>
              r'''
import 'package:translations/l10n/strings_en.dart';

class $Subclass extends StringsEn {}
''',
            _ when code.contains('Subclass') =>
              '''
import 'package:translations/l10n/strings_en.dart';

class Subclass extends StringsEn {
  @override
  String get save => 'Save';
}
''',
            _ => '',
          },
          // ciach doesn't scan `build`, but the uses there count.
          'lib/build/use.dart':
              '''
import 'package:translations/l10n/strings.dart';
${code.contains('StringsEn') ? "import 'package:translations/l10n/strings_en.dart';" : ''}
import 'package:translations/names.dart';

$code''',
          'bin/main.dart': '''
import 'package:translations/l10n/strings.dart';
import 'package:translations/build/use.dart';

void main() {
  const save = 1;
  final size = 'a'.length + save;
  print(size);
  use(Strings.of(1));
}
''',
        });

        check([
          for (final finding in await unusedIn(root))
            if (finding.filePath == _strings) finding.name,
        ]).deepEquals(['size']);
      });
    }
  });

  test(
    'keeps an override that an unused message shares with another unused member',
    () async {
      final root = writeTempPackage('translations', {
        _strings: '''
abstract class Strings {
  String get hello;
}
''',
        'bin/main.dart': '''
import 'package:translations/l10n/strings.dart';

abstract class Greeter {
  String get hello;
}

class FakeStrings implements Strings, Greeter {
  @override
  String get hello => '';
}

void main() => print(<Object>[FakeStrings()].whereType<Greeter>());
''',
      });

      final unused = await unusedIn(root);
      removeDeclarations(unused, root.path);

      await checkAnalyzes(root.path);
      check({
        for (final finding in unused)
          finding.qualifiedName: finding.removalBlocked ? finding.hint : null,
      }).deepEquals({
        'Greeter.hello': Verdict.keptOverrideHint,
        'Strings.hello': Verdict.translationHint('lib/l10n/en.arb'),
      });
    },
  );
}
