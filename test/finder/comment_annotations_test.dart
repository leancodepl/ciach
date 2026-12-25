/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:checks/checks.dart';
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/example_package.dart';
import '../support/example_scans.dart';

void main() {
  setUpAll(resolveExample);

  group('annotation detection ignores comments', () {
    Future<Set<String>> runCommentAnnotations() async {
      final result = await runFinder(
        include: const ['lib/scenarios/comment_annotations.dart'],
        exclude: const [],
      );
      return result.unused.map((d) => d.qualifiedName).toSet();
    }

    test(
      'a doc comment mentioning @override does not skip the declaration',
      () {
        return check(
          runCommentAnnotations(),
        ).completes(.it()..contains('deadOverrideInDoc'));
      },
    );

    test('a trailing comment mentioning @override does not skip it', () {
      return check(
        runCommentAnnotations(),
      ).completes(.it()..contains('deadOverrideTrailing'));
    });

    test('a blank-separated comment mentioning @override does not skip it', () {
      return check(
        runCommentAnnotations(),
      ).completes(.it()..contains('deadOverrideBlankSeparated'));
    });

    test('a doc comment mentioning vm:entry-point does not skip it', () {
      return check(
        runCommentAnnotations(),
      ).completes(.it()..contains('deadEntryPointInDoc'));
    });

    test('a trailing comment mentioning vm:entry-point does not skip it', () {
      return check(
        runCommentAnnotations(),
      ).completes(.it()..contains('deadEntryPointTrailing'));
    });

    test(
      'a blank-separated comment mentioning vm:entry-point does not skip it',
      () {
        return check(
          runCommentAnnotations(),
        ).completes(.it()..contains('deadEntryPointBlankSeparated'));
      },
    );

    test(
      'a file-header block mentioning both literals does not skip the first declaration',
      () {
        return check(
          runCommentAnnotations(),
        ).completes(.it()..contains('deadAfterHeaderBlock'));
      },
    );

    test(
      'an unprefixed block-comment line mentioning @override does not skip it',
      () {
        return check(
          runCommentAnnotations(),
        ).completes(.it()..contains('deadOverrideBareBlock'));
      },
    );

    test(
      'an unprefixed block-comment line mentioning vm:entry-point does not skip it',
      () {
        return check(
          runCommentAnnotations(),
        ).completes(.it()..contains('deadEntryPointBareBlock'));
      },
    );

    test(
      'a real @pragma(vm:entry-point) is still skipped — the string literal survives comment-stripping',
      () async {
        final names = await runCommentAnnotations();
        check(names).doesNotContain('liveByRealPragma');
      },
    );
  });
}
