/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:ciach/src/settle/verdict.dart';
import 'package:test/scaffolding.dart';

import '../support/temp_package.dart';

/// Unused enum values whose removal would change an `index` that code reads.
void main() {
  /// Scans a package with [files], and returns the names of the enum values
  /// that `--remove` leaves because of an `index`, and of those that it removes.
  Future<({Set<String> blocked, Set<String> removed})> scan(
    Map<String, String> files,
  ) async {
    final package = writeTempPackage('pkg', files);
    final result = await Ciach(.new(rootPath: package.path)).run();
    final values = result.unused.where((finding) => finding.isEnumValue);
    return (
      blocked: {
        for (final value in values)
          if (value.removalBlocked && value.hint == Verdict.enumIndexHint)
            value.qualifiedName,
      },
      removed: {
        for (final value in values)
          if (!value.removalBlocked) value.qualifiedName,
      },
    );
  }

  test(
    'only the unused values before a used one are blocked, and only in the enums whose `index` is read',
    () async {
      final (:blocked, :removed) = await scan(const {
        'lib/enums.dart': '''
enum Direct { dead, used, last }
enum Variable { dead, used }
enum Nullable { dead, used }
enum Cascade { dead, used }
enum Element { dead, used }
enum Bounded { dead, used }
enum Inside {
  dead,
  used;

  bool operator <(Inside other) => index < other.index;
}
enum NotRead { dead, used, last }
enum Iterated { dead, used }
enum Unused { a, b }

class Other {
  int index = 0;
}
''',
        'bin/main.dart': '''
import 'package:pkg/enums.dart';

void main() {
  print(Direct.used.index);
  const variable = Variable.used;
  print(variable
      // A comment.
      .index);
  Nullable? nullable;
  print(nullable?.index);
  print(Nullable.used);
  Cascade.used..index;
  print([Element.used][0].index);
  print(Inside.used < Inside.used);
  print([NotRead.used, Bounded.used, Other().index]);
  print([Iterated.used, Iterated.values[0].index]);
}
''',
      });

      check(blocked).deepEquals({
        'Direct.dead',
        'Variable.dead',
        'Nullable.dead',
        'Cascade.dead',
        'Element.dead',
        'Inside.dead',
      });
      check(removed).deepEquals({
        'Direct.last',
        'Bounded.dead',
        'NotRead.dead',
        'NotRead.last',
      });
    },
  );

  group('every enum counts as one with a read `index` when', () {
    for (final MapEntry(key: name, value: code) in const {
      'an `Enum` is read': 'int read(Enum value) => value.index;',
      'a type parameter is read':
          'int read<T extends Enum>(T value) => value.index;',
      'an extension on `Enum` reads it':
          'extension X on Enum { int get read => index; }',
      'a mixin on `Enum` reads it':
          'mixin M on Enum { int get read => index; }',
      'a `dynamic` value is read': 'int read(dynamic value) => value.index;',
      'the result of a call is read':
          'A call() => A.used;\nfinal read = call().index;',
      'a pattern matches it':
          'bool read(Object o) => switch (o) { A(index: 1) => true, _ => false };',
      'a pattern in another enum matches it': '''
enum C {
  c;

  bool read(Object o) => switch (o) { A(index: 1) => true, _ => false };
}''',
      'a pattern in another enum declares a variable for it': '''
enum C {
  c;

  int? read(Object o) => switch (o) { A(:final index) => index, _ => null };
}''',
      'a pattern declares a variable for it':
          'int? read(Object o) => switch (o) { A(:final index) => index, _ => null };',
    }.entries) {
      test(name, () async {
        final (:blocked, :removed) = await scan({
          'lib/enums.dart':
              '''
enum A { dead, used }

enum B { dead, used }

$code
''',
          'bin/main.dart': '''
import 'package:pkg/enums.dart';

void main() => print([A.used, B.used]);
''',
        });
        check(blocked).deepEquals({'A.dead', 'B.dead'});
        check(removed).isEmpty;
      });
    }
  });

  test(
    'what only a blocked value uses stays, and what only a removed value uses goes',
    () async {
      final package = writeTempPackage('pkg', const {
        'lib/enums.dart': '''
const usedByBlocked = 1;
const usedByRemoved = 2;

enum A {
  dead(usedByBlocked),
  used(0),
  last(usedByRemoved);

  const A(this.value);

  final int value;
}
''',
        'bin/main.dart': '''
import 'package:pkg/enums.dart';

void main() => print([A.used.index, A.used.value]);
''',
      });
      final result = await Ciach(.new(rootPath: package.path)).run();
      check(
        result.unused.map((finding) => finding.qualifiedName),
      ).deepEquals(['usedByRemoved', 'A.dead', 'A.last']);
    },
  );

  test(
    'a value stays in every variant of a conditional export when code reads the `index` in one',
    () async {
      const variant = 'enum A { dead, used }\n';
      final package = writeTempPackage('pkg', const {
        'lib/enums.dart':
            "export 'stub.dart' if (dart.library.io) 'io.dart';\n",
        'lib/stub.dart': variant,
        'lib/io.dart': variant,
        'bin/main.dart': '''
import 'package:pkg/enums.dart';

void main() => print(A.used.index);
''',
      });
      final result = await Ciach(.new(rootPath: package.path)).run();
      check({
        for (final finding in result.unused)
          finding.filePath: finding.removalBlocked,
      }).deepEquals({'lib/io.dart': true, 'lib/stub.dart': true});
    },
  );

  test(
    'an `index` that an interface declares counts for the enums that implement it',
    () async {
      final (:blocked, :removed) = await scan(const {
        'lib/enums.dart': '''
abstract interface class Indexed {
  int get index;
}

enum Implements implements Indexed { dead, used }

enum Plain { dead, used }
''',
        'bin/main.dart': '''
import 'package:pkg/enums.dart';

void main() {
  const Indexed indexed = Implements.used;
  print([indexed.index, Plain.used]);
}
''',
      });
      check(blocked).deepEquals({'Implements.dead'});
      check(removed).deepEquals({'Plain.dead'});
    },
  );

  test(
    'the `index` of an enum in another package counts only for that enum',
    () async {
      final (:blocked, :removed) = await scan(const {
        'lib/enums.dart': 'enum A { dead, used }\n',
        'bin/main.dart': '''
import 'dart:io';

import 'package:pkg/enums.dart';

void main() =>
    print([A.used, HttpClientResponseCompressionState.decompressed.index]);
''',
      });
      check(blocked).isEmpty;
      check(removed).deepEquals({'A.dead'});
    },
  );
}
