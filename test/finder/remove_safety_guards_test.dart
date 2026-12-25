/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:ciach/src/settle/never_read_fields.dart';
import 'package:ciach/src/settle/verdict.dart';
import 'package:test/scaffolding.dart';

import '../support/example_package.dart';
import '../support/example_scans.dart';

void main() {
  setUpAll(resolveExample);

  test(
    'reports the dead members of live types, and blocks the removals that would break the code',
    () async {
      final result = await runFinder(
        include: const ['lib/scenarios/guards.dart'],
        exclude: const [],
      );

      check([
        for (final d in result.unused)
          // The functions that use the types, which nothing calls.
          if (d.kind != .function)
            (d.qualifiedName, d.kind.label, d.removalBlocked, d.hint),
      ]).deepEquals([
        // No value is named and `.values` is never read, but the enum itself is
        // used, so removing the values would leave `enum EmptyableStatus {}`.
        ('EmptyableStatus', 'enum', true, Verdict.emptiedEnumHint),
        // Without it, nothing would set the `final label` field.
        ('LabeledBox.new', 'constructor', true, null),
        ('LabeledBox.label', 'field', true, NeverReadFields.hint),
        ('RequiresArg.value', 'field', true, NeverReadFields.hint),
        // Without it, the implicit default constructor would call a `super()`
        // without arguments, which doesn't exist.
        ('ForwardingChild.new', 'constructor', true, null),
        // The class has no final field and the constructor passes nothing on.
        ('MutableBag.new', 'constructor', false, null),
        ('MutableBag.count', 'field', false, null),
        // A sole constructor stays when the implicit `super()` that replaces it
        // would not compile.
        ('ChildOfConstructorlessBase.new', 'constructor', false, null),
        ('ChildOfNamedConstructorBase.new', 'constructor', true, null),
        ('RequiredNamedBase.size', 'field', true, NeverReadFields.hint),
        ('ChildOfRequiredNamedBase.new', 'constructor', true, null),
        ('OptionalNamedBase.required', 'field', true, NeverReadFields.hint),
        ('ChildOfOptionalNamedBase.new', 'constructor', false, null),
      ]);
    },
  );

  test(
    'with `--kinds enum-value`, the dead values of an enum that stays are reported but removal-blocked',
    () async {
      final result = await runFinder(
        include: const ['lib/scenarios/guards.dart'],
        exclude: const [],
        kinds: const {.enumMember},
      );

      check([
        for (final d in result.unused) (d.qualifiedName, d.removalBlocked),
      ]).deepEquals([
        ('EmptyableStatus.pending', true),
        ('EmptyableStatus.settled', true),
      ]);
    },
  );
}
