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

  /// Whether [rule] matches a function annotated with [annotationClasses].
  bool matchesCard(EntryPoint rule, List<AnnotationClass> annotationClasses) =>
      rule.matches(
        declarationAt(
          'lib/a.dart',
          symbol('card'),
          null,
          annotationClasses: annotationClasses,
        ),
      );

  group('EntryPoint.annotationNamed with `matchesClass`', () {
    test('matches a declaration annotated with the class or a subtype', () {
      final rule = EntryPoint.annotationNamed(
        'Story',
        packages: const {'stories'},
        matchesClass: true,
        reason: 'shown',
      );

      check(matchesCard(rule, [annotationClass('Story')])).isTrue;
      check(
        matchesCard(rule, [
          annotationClass('DarkStory', supertypes: ['Story']),
        ]),
      ).isTrue;
      check(
        rule.matches(
          declarationAt(
            'lib/a.dart',
            symbol('card', kind: .method),
            'Gallery',
            annotationClasses: [annotationClass('Story')],
          ),
        ),
      ).isTrue;
      check(matchesCard(rule, [annotationClass('Deprecated')])).isFalse;
      // A declaration named like the class is not annotated with it.
      check(
        rule.matches(declarationAt('lib/a.dart', symbol('Story'), null)),
      ).isFalse;
    });

    test('a package counts only the class from that package', () {
      final rule = EntryPoint.annotationNamed(
        'Story',
        packages: const {'stories'},
        matchesClass: true,
        reason: 'shown',
      );

      check(matchesCard(rule, [annotationClass('Story')])).isTrue;
      check(
        matchesCard(rule, [
          annotationClass('DarkStory', supertypes: ['Story']),
        ]),
      ).isTrue;
      check(
        matchesCard(rule, [annotationClass('Story', package: 'app')]),
      ).isFalse;
      // A class that no package declares, as in the SDK.
      check(
        matchesCard(rule, [annotationClass('Story', package: null)]),
      ).isFalse;
    });

    test('a glob limits the rule to the files that it matches', () {
      final rule = EntryPoint.annotationNamed(
        'Story',
        packages: const {'stories'},
        matchesClass: true,
        reason: 'shown',
        files: ['lib/stories/**'],
      );
      final story = [annotationClass('Story')];

      check(
        rule.matches(
          declarationAt(
            'lib/stories/card.dart',
            symbol('card'),
            null,
            annotationClasses: story,
          ),
        ),
      ).isTrue;
      check(
        rule.matches(
          declarationAt(
            'lib/card.dart',
            symbol('card'),
            null,
            annotationClasses: story,
          ),
        ),
      ).isFalse;
    });

    test('limited to a package, it keeps what it selects', () {
      final rule = EntryPoint.annotationNamed(
        'Story',
        packages: const {'stories'},
        matchesClass: true,
        reason: 'shown',
      ).within('app');

      check(rule).isA<AnnotationNamedEntryPoint>();
      rule as AnnotationNamedEntryPoint;
      check((
        rule.annotation,
        rule.matchesClass,
        rule.reason,
      )).equals(('Story', true, 'shown'));
      check(rule)
        ..has('packages', (a) => a.packages).deepEquals({'stories'})
        ..has('files', (a) => a.files).deepEquals(['app/**']);
    });

    test('asks the server for the classes, and for no package by hover', () {
      final rule = EntryPoint.annotationNamed(
        'Story',
        packages: const {'stories'},
        matchesClass: true,
        reason: 'shown',
      );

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
          matchesCard(rule, [
            annotationClass('DarkStory', supertypes: ['Story']),
          ]),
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

        check(
          [
            annotationClass('Story', argument: 'shown'),
            annotationClass(
              'DarkStory',
              supertypes: ['Story'],
              argument: 'shown',
            ),
            annotationClass('Story', argument: 'hidden'),
            annotationClass('Story'),
          ].map((it) => matchesCard(rule, [it])),
        ).deepEquals([true, true, false, false]);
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
    test('matches a declaration annotated with the class or a subtype', () {
      final rule = EntryPoint.annotationFromConfig('Story', package: 'stories');

      check(matchesCard(rule, [annotationClass('Story')])).isTrue;
      check(
        matchesCard(rule, [
          annotationClass('DarkStory', supertypes: ['Story']),
        ]),
      ).isTrue;
      check(
        rule.matches(
          declarationAt(
            'lib/a.dart',
            symbol('card', kind: .method),
            'Gallery',
            annotationClasses: [annotationClass('Story')],
          ),
        ),
      ).isTrue;
      check(matchesCard(rule, [annotationClass('Deprecated')])).isFalse;
      // A declaration named like the class is not annotated with it.
      check(
        rule.matches(declarationAt('lib/a.dart', symbol('Story'), null)),
      ).isFalse;
    });

    test('a package counts only the class from that package', () {
      final rule = EntryPoint.annotationFromConfig('Story', package: 'stories');

      check(matchesCard(rule, [annotationClass('Story')])).isTrue;
      check(
        matchesCard(rule, [
          annotationClass('DarkStory', supertypes: ['Story']),
        ]),
      ).isTrue;
      check(
        matchesCard(rule, [annotationClass('Story', package: 'app')]),
      ).isFalse;
      // A class that no package declares, as in the SDK.
      check(
        matchesCard(rule, [annotationClass('Story', package: null)]),
      ).isFalse;
    });

    test('a glob limits the rule to the files that it matches', () {
      final rule = EntryPoint.annotationFromConfig(
        'Story',
        package: 'stories',
        files: ['lib/stories/**'],
      );
      final story = [annotationClass('Story')];

      check(
        rule.matches(
          declarationAt(
            'lib/stories/card.dart',
            symbol('card'),
            null,
            annotationClasses: story,
          ),
        ),
      ).isTrue;
      check(
        rule.matches(
          declarationAt(
            'lib/card.dart',
            symbol('card'),
            null,
            annotationClasses: story,
          ),
        ),
      ).isFalse;
    });

    test('limited to a package, it keeps what it selects', () {
      final rule = EntryPoint.annotationFromConfig(
        'Story',
        package: 'stories',
      ).within('app');

      check(rule).isA<AnnotationNamedEntryPoint>();
      rule as AnnotationNamedEntryPoint;
      check((rule.annotation, rule.matchesClass)).equals(('Story', true));
      check(rule)
        ..has('packages', (a) => a.packages).deepEquals({'stories'})
        ..has('files', (a) => a.files).deepEquals(['app/**']);
    });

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
