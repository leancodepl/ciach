/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:checks/checks.dart';
import 'package:ciach/src/conventions/flutter_widgets.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:test/scaffolding.dart';

import '../support/parsed_file.dart';

void main() {
  test('`isStatePairingReference` finds the widget of an `extends State`', () {
    const expected = {
      'class _S extends State<Foo> {}': true,
      'class _S extends w.State<Foo> with M {}': true,
      'class _S extends State<Bar<Foo>> {}': false,
      'class _S extends State<Foo, Bar> {}': false,
      'class _S extends Other<Foo> {}': false,
      'class _S implements State<Foo> {}': false,
      'final State<Foo> s = State();': false,
    };
    check({
      for (final source in expected.keys)
        source: ParsedFile(source).let(
          (file) => file.sources.isStatePairingReference(file.reference('Foo')),
        ),
    }).deepEquals(expected);
  });
}
