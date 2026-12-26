/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:checks/checks.dart';
import 'package:ciach/src/conventions/entry_points.dart';
import 'package:ciach/src/conventions/resolved_declaration.dart';
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/declarations.dart';

/// The rules that select a declaration by the class of the object that an
/// annotation on it creates.
void main() {
  /// The class [type] that an annotation creates, from [package], whose
  /// [supertypes] come from the same package.
  AnnotationClass annotationClass(
    String type, {
    List<String> supertypes = const [],
    String? package = 'stories',
    String? argument,
  }) => .new(.new(type, package), {
    for (final supertype in supertypes) .new(supertype, package),
  }, argument: argument);

  /// A function in the file at [path], annotated with [annotationClasses].
  ResolvedDeclaration declaration(
    List<AnnotationClass> annotationClasses, {
    String path = 'lib/a.dart',
  }) => declarationAt(
    path,
    symbol('card'),
    null,
    annotationClasses: annotationClasses,
  );

  /// The rule for `Story` from `package:stories` and its subtypes in [files],
  /// by the constructor that creates it.
  Map<String, EntryPoint> storyRules({List<String> files = const []}) => {
    'annotationNamed': .annotationNamed(
      'Story',
      packages: const {'stories'},
      matchesClass: true,
      reason: 'shown',
      files: files,
    ),
    'annotationFromConfig': .annotationFromConfig(
      'Story',
      package: 'stories',
      files: files,
      reason: 'shown',
    ),
  };

  group('a rule that matches the class', () {
    for (final MapEntry(key: constructor, value: rule)
        in storyRules().entries) {
      test(
        'selects a declaration annotated with the class from the package or a subtype of it: `$constructor`',
        () {
          final story = annotationClass('Story');
          final declarations = {
            'the class': declaration([story]),
            'a subtype': declaration([
              annotationClass('DarkStory', supertypes: ['Story']),
            ]),
            'the class, on a method': declarationAt(
              'lib/a.dart',
              symbol('card', kind: .method),
              'Gallery',
              annotationClasses: [story],
            ),
            'another class': declaration([annotationClass('Deprecated')]),
            'no annotation, but the name of the class': declarationAt(
              'lib/a.dart',
              symbol('Story'),
              null,
            ),
            'a class from another package': declaration([
              annotationClass('Story', package: 'app'),
            ]),
            'a class that no package declares, as in the SDK': declaration([
              annotationClass('Story', package: null),
            ]),
          };
          check({
            for (final MapEntry(:key, :value) in declarations.entries)
              key: rule.matches(value),
          }).deepEquals({
            'the class': true,
            'a subtype': true,
            'the class, on a method': true,
            'another class': false,
            'no annotation, but the name of the class': false,
            'a class from another package': false,
            'a class that no package declares, as in the SDK': false,
          });
        },
      );

      test('keeps what it selects within a package: `$constructor`', () {
        check(rule.within('app')).isA<AnnotationNamedEntryPoint>()
          ..has(
            'annotation, matchesClass and reason',
            (a) => (a.annotation, a.matchesClass, a.reason),
          ).equals(('Story', true, 'shown'))
          ..has('packages', (a) => a.packages).deepEquals({'stories'})
          ..has('files', (a) => a.files).deepEquals(['app/**']);
      });
    }

    test('applies only to the files that its globs match', () {
      const paths = ['lib/stories/card.dart', 'lib/card.dart'];
      check({
        for (final MapEntry(key: constructor, value: rule) in storyRules(
          files: const ['lib/stories/**'],
        ).entries)
          constructor: paths.where(
            (path) => rule.matches(
              declaration([annotationClass('Story')], path: path),
            ),
          ),
      }).deepEquals({
        'annotationNamed': ['lib/stories/card.dart'],
        'annotationFromConfig': ['lib/stories/card.dart'],
      });
    });
  });

  group('EntryPoint.annotationNamed', () {
    test('asks the server for the classes, and for no package by hover', () {
      final rule = storyRules()['annotationNamed']!;

      check(rule.lookups).deepEquals({ServerLookup.annotationClasses});
      // Only the built-in rules ask for a hover.
      check(
        EntryPoints([rule]).annotationNamesIn('lib/a.dart'),
      ).deepEquals({'JSExport', 'pragma', 'reflectiveTest'});
    });

    test(
      'without `matchesClass`, a subclass of the annotation keeps nothing',
      () {
        final rule = EntryPoint.annotationNamed(
          'Story',
          packages: const {'stories'},
          reason: 'shown',
        );

        check(
          rule.matches(
            declaration([
              annotationClass('DarkStory', supertypes: ['Story']),
            ]),
          ),
        ).isFalse;
      },
    );

    test(
      'with an argument, matches only an object whose constructor call has that first argument',
      () {
        final rule = EntryPoint.annotationNamed(
          'Story',
          packages: const {'stories'},
          matchesClass: true,
          argument: 'shown',
          reason: 'shown',
        );

        bool matches(String name, {String? argument, String? supertype}) =>
            rule.matches(
              declaration([
                annotationClass(
                  name,
                  argument: argument,
                  supertypes: [?supertype],
                ),
              ]),
            );

        check(matches('Story', argument: 'shown')).isTrue;
        check(
          matches('DarkStory', argument: 'shown', supertype: 'Story'),
        ).isTrue;
        check(matches('Story', argument: 'hidden')).isFalse;
        check(matches('Story')).isFalse;
      },
    );

    test('prints as the annotation, its package and its files', () {
      check(
        '${EntryPoint.annotationNamed('Story', packages: {'stories', 'dart:core'}, matchesClass: true, reason: 'shown', files: ['lib/**'])}',
      ).equals(
        'declarations annotated with `@Story` from `package:stories` or `dart:core` or a subtype of it in lib/**',
      );
      check(
        '${EntryPoint.annotationNamed('Story', packages: {'stories'}, reason: 'shown')}',
      ).equals('declarations annotated with `@Story` from `package:stories`');
    });
  });

  group('EntryPoint.annotationFromConfig', () {
    test('prints as the annotation, what counts and its files', () {
      check(
        '${EntryPoint.annotationFromConfig('Story', package: 'stories', files: ['lib/**'])}',
      ).equals(
        'declarations annotated with `@Story` from `package:stories` or a subtype of it in lib/**',
      );
    });

    test('rejects an `@` before the class name, with a hint', () {
      check(() => EntryPoint.annotationFromConfig('@Story', package: 'stories'))
          .throws<FormatException>()
          .message
          .contains('without `@`, such as `Story`');
    });

    test('rejects an annotation that is not a class name', () {
      for (final annotation in ['', 'a-b', 'Story.dark', 'Story()']) {
        check(
          () => EntryPoint.annotationFromConfig(annotation, package: 'stories'),
          because: "for '$annotation'",
        ).throws<FormatException>().message.contains('not a class name');
      }
    });

    test('rejects a package that is not a package name', () {
      for (final package in ['', 'package:stories', 'Stories', 'a-b']) {
        check(
          () => EntryPoint.annotationFromConfig('Story', package: package),
          because: "for '$package'",
        ).throws<FormatException>().message.contains('not a package name');
      }
    });
  });
}
