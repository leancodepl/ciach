/*
 * AI-Provenance:
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:ciach/ciach.dart';
import 'package:ciach/src/settle/never_read_fields.dart';
import 'package:ciach/src/settle/verdict.dart';
import 'package:collection/collection.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../support/dart_analyze.dart';
import '../support/example_package.dart';
import '../support/example_scans.dart';
import '../support/temp_package.dart';

void main() {
  test(
    'keeps an unused field whose initializer runs when an object is created and may have a side effect',
    () async {
      await resolveExample();

      final result = await runFinder(
        include: const ['lib/scenarios/field_initializers*.dart'],
        exclude: const [],
        transitive: true,
      );

      final byRemoval = result.unused.groupListsBy(
        (d) => (blocked: d.removalBlocked, hint: d.hint),
      );
      expect(
        {
          for (final MapEntry(:key, value: findings) in byRemoval.entries)
            key: {for (final finding in findings) finding.qualifiedName},
        },
        {
          (blocked: false, hint: null): {
            'Mode',
            'PrefixedMode',
            'prefixedFunction',
            for (final field in [
              'none',
              'number',
              'adjacentStrings',
              'multiLineString',
              'nothing',
              'mode',
              'shorthandMode',
              'prefixedMode',
              'type',
              'genericType',
              'constant',
              'constantList',
              'emptyList',
              'emptyMap',
              'typeArguments',
              'nested',
              'functionLiteral',
              'asyncFunctionLiteral',
              'function',
              'prefixedFunction',
              'staticMethod',
              'constructor',
              'record',
              'namedRecord',
              'onlyNamedRecord',
              'constantSet',
              'constantAsMapValue',
              'safeKeys',
              'lateCall',
              'staticCall',
            ])
              'RemovedInitializers.$field',
            'SharedStatement.first',
            'SharedStatement.last',
            'MixinFields.mixinNumber',
            'ConstConstructor.sum',
            'NamedConstConstructor.sum',
            'PrimaryConstConstructor.sum',
            'EnumFields.enumNumber',
            'EnumFields.enumSum',
            'OverriddenInUnused.x',
            'UnusedOverriding',
            'Declared.overriddenByNumber',
            'UnusedWithCall',
          },
          (blocked: true, hint: Verdict.sideEffectHint): {
            for (final field in [
              'subscription',
              'instance',
              'genericInstances',
              'shorthandInstance',
              'cascade',
              'variable',
              'getter',
              'callInList',
              'spread',
              'interpolation',
              'afterConstant',
              'operator',
              'calledLiteral',
              'calledStaticMethod',
              'callInRecord',
              'instanceMethod',
              'constantInSet',
              'constantAsMapKey',
              'constantRecordInSet',
              'constantSetInList',
            ])
              'KeptInitializers.$field',
            'SharedStatement.called',
            'MixinFields.mixinCall',
            'ConstFactory.sum',
            'Declared.overriddenByCall',
          },
          (blocked: true, hint: NeverReadFields.hint): {
            'ConstructorValues.fromList',
            'ConstructorValues.inBody',
          },
        },
      );
    },
  );

  test(
    '`--remove` deletes the neighbors of a field that stays, and keeps what that field uses',
    () async {
      final root = writeTempPackage('field_initializers', {
        'lib/a.dart': '''
int _listen() => _nested();

int _nested() {
  print('listening');
  return 1;
}

class Listener {
  final first = 1, called = _listen(), last = 2;
  late final lazy = _unused();
}

void main() => print(Listener());

int _unused() => 1;
''',
      }).path;
      final result = await Ciach(.new(rootPath: root)).run();

      removeDeclarations(result.unused, root);

      expect(File(p.join(root, 'lib', 'a.dart')).readAsStringSync(), '''
int _listen() => _nested();

int _nested() {
  print('listening');
  return 1;
}

class Listener {
  final called = _listen();
}

void main() => print(Listener());

''');
      expect((await dartAnalyze(root)).exitCode, 0);
    },
  );

  test(
    'keeps every override of a member that stays because of one of them',
    () async {
      final root = writeTempPackage('field_initializer_overrides', {
        'lib/a.dart': '''
abstract class Base {
  int get x;
}

abstract class OtherBase {
  int get x;
  int get y;
}

class WithCall implements Base {
  @override
  final x = DateTime.now().hour;
}

class WithNumber implements Base, OtherBase {
  @override
  final x = 1;
  @override
  final y = 1;
}

void main() => print(<Object>[WithCall(), WithNumber()]);
''',
      }).path;
      final result = await Ciach(
        .new(rootPath: root, skipOverrides: false),
      ).run();

      removeDeclarations(result.unused, root);

      expect((await dartAnalyze(root)).exitCode, 0);
      expect(
        {
          for (final finding in result.unused)
            finding.qualifiedName: finding.hint,
        },
        {
          'Base.x': Verdict.sideEffectHint,
          'WithCall.x': Verdict.sideEffectHint,
          'WithNumber.x': Verdict.keptOverrideHint,
          'OtherBase.x': Verdict.keptOverrideHint,
          'OtherBase.y': null,
          'WithNumber.y': null,
        },
      );
    },
  );
}
